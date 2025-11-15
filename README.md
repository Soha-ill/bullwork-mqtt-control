MQTT Vehicle Control & Monitoring App

This is a Flutter mobile application built for the Bullwork Mobility app development task. The app allows users to manage and control simulated vehicles in real-time using the MQTT protocol.

Features

Vehicle Management: Save, connect to, and delete multiple vehicle configurations.

Local Storage: All configurations are saved locally using Hive.

State Management: App state is managed cleanly using Provider (as requested in the original JD).

Real-time Monitoring: Subscribe to vehicle topics and see live messages with timestamps.

Joystick Control: Publish linear and angular velocity from a virtual joystick.

Manual Control: Publish specific linear/angular values from text inputs.

1. MQTT Broker Setup (Backend)

The app requires a running MQTT broker. These steps use Homebrew to install and run Mosquitto directly on macOS.

Prerequisites

Homebrew installed on your Mac.

The mosquitto.conf file (included in this project's root folder).

How to Run the Broker

Install Mosquitto:
Open your terminal and run:

brew install mosquitto


Run the Broker:
In your terminal, cd into this project's root folder (the one containing mosquitto.conf) and run:

mosquitto -c mosquitto.conf


This will start the broker. You must leave this terminal window running in the background.

2. Flutter App Setup

Prerequisites

Flutter SDK (version 3.0.0 or higher)

For macOS:

Xcode installed.

CocoaPods installed (brew install cocoapods).

An IDE (VS Code or Android Studio)

A running emulator or a physical device.

How to Run the App

Get Dependencies:

flutter pub get


Generate Hive Model:
This step is required to generate the main.g.dart file for the local database.

dart run build_runner build --delete-conflicting-outputs


macOS Only: Fix Network Permissions
To allow the app to connect to the network, you must edit the following file:

macos/Runner/DebugProfile.entitlements

Add this key inside the <dict>:

<key>com.apple.security.network.client</key>
<true/>


(Note: Do the same for Release.entitlements for a release build).

Run the App:
Make sure your Mosquitto broker is running in another terminal.

flutter run -d macos


(Or select your preferred Android/iOS device).

Test Topics

Subscribe Topic: vehicle/telemetry

Publish Topic: vehicle/control

Broker URL for App

When you "Add Vehicle" in the app, use this as the MQTT Broker URL:

For macOS App: localhost
For iOS Simulator: localhost
For Android Emulator: 10.0.2.2 (This is Android's special address for your computer's localhost)