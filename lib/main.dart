// This single file contains the complete, runnable Flutter application.
import 'dart:io'; // Used for platform-specific IP
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mqtt_client/mqtt_client.dart' as mqtt;
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:flutter_joystick/flutter_joystick.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'dart:async';
import 'dart:convert';

// --- Part 1: HIVE MODEL (Local Storage) ---
// We define the data model for a Vehicle Configuration.
// This needs a 'part' file for Hive's code generator.
part 'main.g.dart';

@HiveType(typeId: 0)
class VehicleConfig extends HiveObject {
  @HiveField(0)
  late String id;

  @HiveField(1)
  late String name;

  @HiveField(2)
  late String brokerUrl;

  @HiveField(3)
  late String port;

  @HiveField(4)
  late String subscribeTopic;

  @HiveField(5)
  late String publishTopic;

  VehicleConfig({
    required this.id,
    required this.name,
    required this.brokerUrl,
    required this.port,
    required this.subscribeTopic,
    required this.publishTopic,
  });
}

// --- Part 2: HELPER MODEL (for Live Messages) ---
// A simple class to hold formatted messages for the UI.
class AppMessage {
  final String topic;
  final String message;
  final String timestamp;

  AppMessage({
    required this.topic,
    required this.message,
    required this.timestamp,
  });
}

// --- Part 3: STATE MANAGEMENT (Providers) ---

// === Provider 1: VehicleProvider ===
// Manages the list of saved vehicles using Hive.
class VehicleProvider extends ChangeNotifier {
  static const String _boxName = 'vehicleBox';
  Box<VehicleConfig>? _vehicleBox;

  List<VehicleConfig> _vehicles = [];
  List<VehicleConfig> get vehicles => _vehicles;

  VehicleProvider() {
    // Open the Hive box when the provider is created
    _initHive();
  }

  Future<void> _initHive() async {
    _vehicleBox = await Hive.openBox<VehicleConfig>(_boxName);
    loadVehicles();
  }

  // Load all vehicles from the Hive box into the local list
  void loadVehicles() {
    _vehicles = _vehicleBox?.values.toList() ?? [];
    notifyListeners();
  }

  // Add a new vehicle to the Hive box
  Future<void> addVehicle(VehicleConfig vehicle) async {
    await _vehicleBox?.put(vehicle.id, vehicle);
    loadVehicles();
  }

  // Delete a vehicle from the Hive box
  Future<void> deleteVehicle(String id) async {
    await _vehicleBox?.delete(id);
    loadVehicles();
  }
}

// === Provider 2: MqttDashboardProvider ===
// Manages the *active* MQTT connection for ONE vehicle.
// A new instance of this provider is created for the dashboard screen.
class MqttDashboardProvider extends ChangeNotifier {
  final VehicleConfig config;
  MqttServerClient? client;

  // Connection status
  mqtt.MqttConnectionState _connectionState = mqtt.MqttConnectionState.disconnected;
  mqtt.MqttConnectionState get connectionState => _connectionState;

  // List of live messages
  final List<AppMessage> _messages = [];
  List<AppMessage> get messages => _messages;

  MqttDashboardProvider({required this.config}) {
    // When the provider is created, start the connection process.
    _connect();
  }

  // Main connection logic
  Future<void> _connect() async {
    // --- Client Setup ---
    // Use 10.0.2.2 for Android emulator to access host's localhost
    String broker = config.brokerUrl;
    if (broker == 'localhost' && Platform.isAndroid) {
      broker = '10.0.2.2';
    }

    client = MqttServerClient(broker, 'flutter_client_${config.id}');
    client!.port = int.tryParse(config.port) ?? 1883;

    // --- Connection Callbacks ---
    client!.logging(on: false); // Disable for production
    client!.keepAlivePeriod = 60;
    client!.onConnected = _onConnected;
    client!.onDisconnected = _onDisconnected;
    client!.onSubscribed = _onSubscribed;
    client!.onSubscribeFail = _onSubscribeFail;

    // Set connection state to "connecting"
    _updateConnectionState(mqtt.MqttConnectionState.connecting);

    // --- Error Handling ---
    try {
      await client!.connect();
    } catch (e) {
      print('MQTT_CLIENT::Exception - $e');
      _updateConnectionState(mqtt.MqttConnectionState.faulted);
      client!.disconnect();
    }

    // --- Message Stream Listener ---
    // This is the core of real-time updates.
    // We listen to the client's 'updates' stream.
    client!.updates?.listen((List<mqtt.MqttReceivedMessage<mqtt.MqttMessage>> c) {
      final mqtt.MqttPublishMessage recMess = c[0].payload as mqtt.MqttPublishMessage;
      final String payload = mqtt.MqttPublishPayload.bytesToStringAsString(recMess.payload.message);

      // Add the formatted message to our list
      _addMessage(
        c[0].topic,
        payload,
      );
    });
  }

  // Publish a message to the publish topic
  void publish(String message) {
    if (client == null || _connectionState != mqtt.MqttConnectionState.connected) {
      return; // Don't publish if not connected
    }
    final builder = mqtt.MqttClientPayloadBuilder();
    builder.addString(message);
    client!.publishMessage(
      config.publishTopic,
      mqtt.MqttQos.atMostOnce, // QoS 0: Fast, fire-and-forget
      builder.payload!,
    );
  }

  // --- Helper Methods ---

  // Add a message to the UI list and notify listeners
  void _addMessage(String topic, String message) {
    final timestamp = DateFormat('HH:mm:ss').format(DateTime.now());
    _messages.insert(0, AppMessage(topic: topic, message: message, timestamp: timestamp));
    notifyListeners();
  }

  // Update connection state and notify UI
  void _updateConnectionState(mqtt.MqttConnectionState state) {
    _connectionState = state;
    notifyListeners();
  }

  // --- MQTT-Specific Callbacks ---
  void _onConnected() {
    _updateConnectionState(mqtt.MqttConnectionState.connected);
    // Subscribe to the topic
    client!.subscribe(config.subscribeTopic, mqtt.MqttQos.atMostOnce);
    _addMessage("System", "Connected and subscribed to '${config.subscribeTopic}'");
  }

  void _onDisconnected() {
    _updateConnectionState(mqtt.MqttConnectionState.disconnected);
    _addMessage("System", "Disconnected");
  }

  void _onSubscribed(String topic) {
    print('MQTT_CLIENT::Subscribed to $topic');
  }

  void _onSubscribeFail(String topic) {
    print('MQTT_CLIENT::Failed to subscribe to $topic');
    _addMessage("System", "Error: Failed to subscribe to '$topic'");
  }

  // --- Cleanup ---
  // We must disconnect when the provider is disposed (screen is closed).
  @override
  void dispose() {
    client?.disconnect();
    super.dispose();
  }
}

// --- Part 4: MAIN APPLICATION ---
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // --- Hive Initialization ---
  // 1. Get the app's document directory
  final appDocumentDir = await getApplicationDocumentsDirectory();
  // 2. Initialize Hive in that directory
  await Hive.initFlutter(appDocumentDir.path);
  // 3. Register our custom model Adapter
  Hive.registerAdapter(VehicleConfigAdapter());

  // Run the app, wrapped in our providers
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // --- Provider Setup ---
    // We use MultiProvider to make our services available
    // to the entire widget tree.
    return MultiProvider(
      providers: [
        // This provider manages the list of vehicles and is
        // created once and available for the app's lifetime.
        ChangeNotifierProvider(
          create: (context) => VehicleProvider(),
        ),
        // The MqttDashboardProvider will be created *later*
        // when we navigate to the dashboard screen.
      ],
      child: MaterialApp(
        title: 'Bullwork MQTT Control',
        theme: ThemeData(
          // 1. Set the brightness to light (white background)
          brightness: Brightness.light,

          // 2. Define your purple color (165, 42, 249)
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color.fromRGBO(165, 42, 249, 1),
            // Ensure the main background is white
            background: Colors.white,
          ),

          useMaterial3: true,

          // 3. Set the scaffold (main app background) to white
          scaffoldBackgroundColor: Colors.white,

          // 4. Style the app bar to match
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black, // Make text/icons black
            elevation: 0, // Remove shadow
            titleTextStyle: TextStyle(
              color: Colors.black,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
            iconTheme: IconThemeData(color: Colors.black),
          ),

          // 5. Style the cards
          cardTheme: CardThemeData(
            color: Colors.grey[50], // A very light grey for cards
            elevation: 0.5,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: Colors.grey[300]!),
            ),
          ),

          // 6. Style the buttons with your purple
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color.fromRGBO(165, 42, 249, 1), // Your purple
              foregroundColor: Colors.white, // White text on buttons
            ),
          ),

          floatingActionButtonTheme: const FloatingActionButtonThemeData(
            backgroundColor: Color.fromRGBO(165, 42, 249, 1), // Your purple
            foregroundColor: Colors.white,
          ),

          // 7. Style the bottom navigation bar
          bottomNavigationBarTheme: const BottomNavigationBarThemeData(
            selectedItemColor: Color.fromRGBO(165, 42, 249, 1), // Your purple
            unselectedItemColor: Colors.grey,
            backgroundColor: Colors.white,
          ),

          // 8. Style text fields
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.grey[100],
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            labelStyle: const TextStyle(color: Colors.black54),
          ),
        ),
        //
        // *** THIS IS THE CHANGE ***
        // We now start on the new HomeScreen (the menu)
        //
        home: const HomeScreen(),
      ),
    );
  }
}

// --- Part 5: SCREENS ---

//
// === Screen 1: HomeScreen (NEW LANDING PAGE) ===
// This is the new main screen with two purple buttons.
//
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bullwork MQTT Control'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch, // Makes buttons wide
            children: [
              // Button 1: Add Vehicle
              ElevatedButton.icon(
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Add Vehicle'),
                onPressed: () {
                  // Navigates to the form
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const AddVehicleScreen()),
                  );
                },
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 20),
              // Button 2: Vehicle List
              ElevatedButton.icon(
                icon: const Icon(Icons.list_alt),
                label: const Text('Vehicle List'),
                onPressed: () {
                  // Navigates to the list screen
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const VehicleListScreen()),
                  );
                },
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

//
// === Screen 2: VehicleListScreen (The old HomeScreen) ===
// Shows the list of saved vehicles.
//
class VehicleListScreen extends StatelessWidget {
  const VehicleListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Vehicles'),
      ),
      // Use a Consumer to get the list of vehicles from the provider
      body: Consumer<VehicleProvider>(
        builder: (context, provider, child) {
          if (provider.vehicles.isEmpty) {
            return const Center(
              child: Text(
                'No vehicles added yet.\nGo back and add one.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: Colors.black54),
              ),
            );
          }
          // Display the list of vehicles
          return ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: provider.vehicles.length,
            itemBuilder: (context, index) {
              final vehicle = provider.vehicles[index];
              return _VehicleCard(vehicle: vehicle);
            },
          );
        },
      ),
      // You can keep this button or remove it,
      // since we have "Add Vehicle" on the home screen.
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          // Navigate to the AddVehicleScreen
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => const AddVehicleScreen()),
          );
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}

// A custom widget for the vehicle card on the home screen
class _VehicleCard extends StatelessWidget {
  const _VehicleCard({required this.vehicle});
  final VehicleConfig vehicle;

  @override
  Widget build(BuildContext context) {
    // We use a "getter" for the provider
    // (context.read) inside the callback for simplicity.
    final vehicleProvider = context.read<VehicleProvider>();

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              vehicle.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black),
            ),
            const SizedBox(height: 8),
            Text(
              '${vehicle.brokerUrl}:${vehicle.port}',
              style: const TextStyle(fontSize: 14, color: Colors.black54),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // --- Delete Button ---
                TextButton.icon(
                  icon: const Icon(Icons.delete, color: Colors.redAccent),
                  label: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
                  onPressed: () {
                    // Show a confirmation dialog
                    _showDeleteConfirmation(context, vehicleProvider);
                  },
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  ),
                ),
                // --- Connect Button ---
                ElevatedButton.icon(
                  icon: const Icon(Icons.sensors, size: 18),
                  label: const Text('Connect'),
                  onPressed: () {
                    // Navigate to the Dashboard
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => VehicleDashboardScreen(vehicle: vehicle),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Helper method to show a confirmation dialog before deleting
  void _showDeleteConfirmation(BuildContext context, VehicleProvider provider) {
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Delete Vehicle?'),
          content: Text('Are you sure you want to delete "${vehicle.name}"?'),
          actions: <Widget>[
            TextButton(
              child: const Text('Cancel'),
              onPressed: () {
                Navigator.of(ctx).pop();
              },
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              child: const Text('Delete'),
              onPressed: () {
                provider.deleteVehicle(vehicle.id);
                Navigator.of(ctx).pop();
              },
            ),
          ],
        );
      },
    );
  }
}

//
// === Screen 3: AddVehicleScreen (The Form) ===
//
class AddVehicleScreen extends StatefulWidget {
  const AddVehicleScreen({super.key});

  @override
  State<AddVehicleScreen> createState() => _AddVehicleScreenState();
}

class _AddVehicleScreenState extends State<AddVehicleScreen> {
  final _formKey = GlobalKey<FormState>();

  // Controllers for the text fields
  final _nameController = TextEditingController();
  final _brokerController = TextEditingController();
  final _portController = TextEditingController(text: '1883');
  final _subTopicController = TextEditingController();
  final _pubTopicController = TextEditingController();

  // --- Autofill for easy testing ---
  void _autoFillDemoData() {
    _nameController.text = 'Test Vehicle';
    // Use 10.0.2.2 for Android emulators, localhost for others
    _brokerController.text = Platform.isAndroid ? '10.0.2.2' : 'localhost';
    _portController.text = '1883';
    _subTopicController.text = 'vehicle/telemetry';
    _pubTopicController.text = 'vehicle/control';
  }

  @override
  void dispose() {
    // Clean up controllers
    _nameController.dispose();
    _brokerController.dispose();
    _portController.dispose();
    _subTopicController.dispose();
    _pubTopicController.dispose();
    super.dispose();
  }

  // --- Save Logic ---
  void _saveVehicle() {
    // 1. Validate the form
    if (_formKey.currentState!.validate()) {
      // 2. Create a new VehicleConfig object
      final newVehicle = VehicleConfig(
        id: const Uuid().v4(), // Generate a unique ID
        name: _nameController.text,
        brokerUrl: _brokerController.text,
        port: _portController.text,
        subscribeTopic: _subTopicController.text,
        publishTopic: _pubTopicController.text,
      );

      // 3. Use the provider to add it to Hive
      // We use context.read() for a one-time function call.
      context.read<VehicleProvider>().addVehicle(newVehicle);

      // 4. Go back to the previous screen
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Add New Vehicle'),
        actions: [
          // A helper button to fill in test data quickly
          IconButton(
            icon: const Icon(Icons.build_circle_outlined),
            tooltip: 'Autofill Test Data',
            onPressed: _autoFillDemoData,
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Form(
            key: _formKey,
            child: Column(
              children: <Widget>[
                _buildTextFormField(
                  controller: _nameController,
                  label: 'Vehicle Name',
                  icon: Icons.directions_car,
                ),
                _buildTextFormField(
                  controller: _brokerController,
                  label: 'MQTT Broker URL',
                  icon: Icons.public,
                  hint: 'localhost or 10.0.2.2',
                ),
                _buildTextFormField(
                  controller: _portController,
                  label: 'Port',
                  icon: Icons.numbers,
                  keyboardType: TextInputType.number,
                ),
                _buildTextFormField(
                  controller: _subTopicController,
                  label: 'Subscribe Topic',
                  icon: Icons.download,
                  hint: 'vehicle/telemetry',
                ),
                _buildTextFormField(
                  controller: _pubTopicController,
                  label: 'Publish Topic',
                  icon: Icons.upload,
                  hint: 'vehicle/control',
                ),
                const SizedBox(height: 24),
                // --- Save Button ---
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _saveVehicle,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    ),
                    child: const Text('Save Vehicle', style: TextStyle(fontSize: 16)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Helper widget for a styled text field
  Widget _buildTextFormField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: Icon(icon, color: Colors.grey[600]),
        ),
        keyboardType: keyboardType,
        validator: (value) {
          if (value == null || value.isEmpty) {
            return 'Please enter a $label';
          }
          return null;
        },
      ),
    );
  }
}

//
// === Screen 4: VehicleDashboardScreen (The Dashboard) ===
//
class VehicleDashboardScreen extends StatefulWidget {
  final VehicleConfig vehicle;
  const VehicleDashboardScreen({super.key, required this.vehicle});

  @override
  State<VehicleDashboardScreen> createState() => _VehicleDashboardScreenState();
}

class _VehicleDashboardScreenState extends State<VehicleDashboardScreen> {
  int _currentIndex = 0; // For the bottom navigation

  // We build the list of tabbed views
  late final List<Widget> _tabs;

  @override
  void initState() {
    super.initState();
    // The views are created once and stored
    _tabs = [
      const LiveMessagesView(),
      const JoystickView(),
      const ManualCommandView(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    // --- THIS IS THE KEY ---
    // We create a *new* instance of MqttDashboardProvider.
    // This provider will now only exist for this dashboard screen.
    // When this screen is closed (disposed), the provider
    // will also be disposed, and it will disconnect the client.
    return ChangeNotifierProvider(
      create: (context) => MqttDashboardProvider(config: widget.vehicle),
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.vehicle.name),
          // We use a Consumer to show the connection status in the AppBar
          actions: [
            Consumer<MqttDashboardProvider>(
              builder: (context, provider, child) {
                // Get the status and a color
                final status = provider.connectionState;
                final (text, color) = switch (status) {
                  mqtt.MqttConnectionState.connected => ('Connected', Colors.green),
                  mqtt.MqttConnectionState.connecting => ('Connecting...', Colors.orange),
                  _ => ('Disconnected', Colors.red),
                };

                return Padding(
                  padding: const EdgeInsets.only(right: 16.0),
                  child: Row(
                    children: [
                      CircleAvatar(radius: 6, backgroundColor: color),
                      const SizedBox(width: 8),
                      Text(text),
                    ],
                  ),
                );
              },
            )
          ],
        ),
        // The body shows the currently selected tab
        body: IndexedStack(
          index: _currentIndex,
          children: _tabs,
        ),
        // The bottom navigation bar switches the tab
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: (index) => setState(() => _currentIndex = index),
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.message),
              label: 'Live',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.gamepad),
              label: 'Joystick',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.input),
              label: 'Manual',
            ),
          ],
        ),
      ),
    );
  }
}

// --- Part 6: DASHBOARD TABS ---
// These are the three views shown in the dashboard.

// === Tab 1: LiveMessagesView ===
class LiveMessagesView extends StatelessWidget {
  const LiveMessagesView({super.key});

  @override
  Widget build(BuildContext context) {
    // We "watch" the provider. When messages change, this widget rebuilds.
    final messages = context.watch<MqttDashboardProvider>().messages;

    return ListView.builder(
      reverse: true, // Shows new messages at the bottom
      padding: const EdgeInsets.all(8),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final msg = messages[index];
        return Card(
          // Custom color for System messages
          color: msg.topic == "System" ? Colors.blue[50] : Colors.white,
          child: ListTile(
            title: Text(msg.message),
            subtitle: Text('Topic: ${msg.topic} - ${msg.timestamp}'),
            isThreeLine: true,
          ),
        );
      },
    );
  }
}

// === Tab 2: JoystickView ===
class JoystickView extends StatelessWidget {
  const JoystickView({super.key});

  @override
  Widget build(BuildContext context) {
    // We use context.read() because we are only calling a function,
    // not watching for state changes.
    final provider = context.read<MqttDashboardProvider>();

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            'Joystick Control',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 32),
          Joystick(
            // Make the joystick purple
            stick: JoystickStick(
              decoration: JoystickStickDecoration(
                color: const Color.fromRGBO(165, 42, 249, 1),
              ),
            ),
            // Make the background light grey
            base: JoystickBase(
              decoration: JoystickBaseDecoration(
                color: Colors.grey[200],
              ),
            ),
            listener: (details) {
              // --- Joystick Logic ---
              // 1. Get x and y (-1.0 to 1.0)
              // We reverse 'y' so that "up" is positive linear
              final linear = -details.y;
              final angular = details.x;

              // 2. Format the JSON payload
              final payload = {
                "linear": linear.toStringAsFixed(2), // 2 decimal places
                "angular": angular.toStringAsFixed(2),
              };

              // 3. Publish to MQTT
              provider.publish(jsonEncode(payload));
            },
            onStickDragEnd: () {
              // --- Stop when joystick is released ---
              final payload = {
                "linear": "0.00",
                "angular": "0.00",
              };
              provider.publish(jsonEncode(payload));
            },
          ),
          const SizedBox(height: 32),
          Text(
            'Publishing to: ${provider.config.publishTopic}',
            style: const TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

// === Tab 3: ManualCommandView ===
class ManualCommandView extends StatefulWidget {
  const ManualCommandView({super.key});

  @override
  State<ManualCommandView> createState() => _ManualCommandViewState();
}

class _ManualCommandViewState extends State<ManualCommandView> {
  final _linearController = TextEditingController(text: '0.0');
  final _angularController = TextEditingController(text: '0.0');

  @override
  void dispose() {
    _linearController.dispose();
    _angularController.dispose();
    super.dispose();
  }

  void _publish(BuildContext context) {
    final provider = context.read<MqttDashboardProvider>();

    final payload = {
      "linear": _linearController.text,
      "angular": _angularController.text,
    };
    provider.publish(jsonEncode(payload));

    // Show a confirmation
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Published manual command!'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Manual Control',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 24),
          _buildTextFormField(
            controller: _linearController,
            label: 'Linear Value (-1.0 to 1.0)',
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 16),
          _buildTextFormField(
            controller: _angularController,
            label: 'Angular Value (-1.0 to 1.0)',
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.publish),
              label: const Text('Publish Command'),
              onPressed: () => _publish(context),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Helper widget
  Widget _buildTextFormField({
    required TextEditingController controller,
    required String label,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
      ),
      keyboardType: keyboardType,
    );
  }
}