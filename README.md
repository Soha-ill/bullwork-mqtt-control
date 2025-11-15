MQTT Vehicle Control & Monitoring App
This is a Flutter mobile application built for the Bullwork Mobility app development task. The app allows users to manage and control simulated vehicles in real-time using the MQTT protocol.

This project was built to fulfill all task requirements, demonstrating a clean architecture, real-time data handling, and local persistence.

Features
Vehicle Management: Save, connect to, and delete multiple vehicle configurations.

Local Storage: All configurations are saved locally using hive_flutter.

State Management: App state is managed cleanly using provider (as requested in the original JD).

Real-time Monitoring: Subscribe to vehicle topics and see live messages with timestamps.

Joystick Control: Publish linear and angular velocity from a virtual joystick.

Manual Control: Publish specific linear/angular values from text inputs.

Solution Architecture
This app is built using a clean, scalable architecture that separates concerns.

Tech Stack
State Management: provider

VehicleProvider: A ChangeNotifier that manages the list of saved vehicles. It is the single source of truth for all CRUD (Create, Read, Update, Delete) operations with the Hive database.

MqttDashboardProvider: A separate ChangeNotifier that is created when the user connects to a vehicle. It manages the entire lifecycle of the active MQTT connection. When the dashboard is closed, this provider is disposed, and the MQTT client is automatically disconnected.

Local Storage: hive_flutter

Used as a fast, lightweight key-value database.

It stores a "box" of VehicleConfig objects, allowing user configurations to persist between app launches.

Real-time Communication: mqtt_client

Manages the connection to the Mosquitto broker.

The MqttDashboardProvider uses the client to publish and subscribe.

UI: flutter_joystick

Used to create the interactive joystick control.

Core Logic
Publishing (Sending Data):

The JoystickView and ManualCommandView widgets call the publish() method on the MqttDashboardProvider.

This method creates a Map of the data (e.g., {"linear": "0.50", "angular": "0.20"}).

This Map is encoded into a JSON string using dart:convert.

The client then publishes this JSON string to the vehicle/control topic with QoS 0 (At Most Once). This was chosen for low-latency and high-frequency joystick data, where losing a single packet is not critical.

Subscribing (Receiving Data):

When the MqttDashboardProvider successfully connects, its _onConnected callback is triggered.

Inside this callback, the client subscribes to the vehicle/telemetry topic.

The provider then listens to the client.updates Stream.

When a new message arrives on the stream, the provider formats it, adds it to a List<AppMessage>, and calls notifyListeners() to update the "Live" feed instantly.

1. Backend Setup (MQTT Broker)
The app requires a running MQTT broker. These steps use Homebrew to install and run Mosquitto directly on macOS.

Prerequisites
Homebrew installed on your Mac.

The mosquitto.conf file (included in this project's root folder).

How to Run the Broker
Install Mosquitto: Open your terminal and run:


brew install mosquitto
Run the Broker: In your terminal, cd into this project's root folder (the one containing mosquitto.conf) and run:

mosquitto -c mosquitto.conf
This will start the broker. You must leave this terminal window running in the background.

2. Flutter App Setup
Prerequisites
Flutter SDK (version 3.0.0 or higher)

An IDE (VS Code or Android Studio)

A running emulator or a physical device.

For macOS users:

Xcode installed.

CocoaPods installed (brew install cocoapods).

How to Run the App
Get Dependencies:


flutter pub get
Generate Hive Model: This step is required once to generate the main.g.dart file for the local database.

dart run build_runner build --delete-conflicting-outputs
macOS Only: Fix Network Permissions To allow the app to connect to the network, you must edit the following file:

macos/Runner/DebugProfile.entitlements

Add this key-value pair inside the <dict>:

XML

<key>com.apple.security.network.client</key>
<true/>
(Note: Do the same for Release.entitlements for a release build).

Run the App: Make sure your Mosquitto broker is running in another terminal.


flutter run
Then, select your target device (e.g., macos, iPhone 14 Simulator, etc.).

3. How to Test
Test Topics
Subscribe Topic: vehicle/telemetry

Publish Topic: vehicle/control

Broker URL for App
When you "Add Vehicle" in the app, use this as the MQTT Broker URL:

For macOS App: localhost
For iOS Simulator: localhost
For Android Emulator: 10.0.2.2 (This is Android's special address for your computer's localhost)
