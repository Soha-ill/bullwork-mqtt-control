// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'main.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class VehicleConfigAdapter extends TypeAdapter<VehicleConfig> {
  @override
  final int typeId = 0;

  @override
  VehicleConfig read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return VehicleConfig(
      id: fields[0] as String,
      name: fields[1] as String,
      brokerUrl: fields[2] as String,
      port: fields[3] as String,
      subscribeTopic: fields[4] as String,
      publishTopic: fields[5] as String,
    );
  }

  @override
  void write(BinaryWriter writer, VehicleConfig obj) {
    writer
      ..writeByte(6)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.brokerUrl)
      ..writeByte(3)
      ..write(obj.port)
      ..writeByte(4)
      ..write(obj.subscribeTopic)
      ..writeByte(5)
      ..write(obj.publishTopic);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VehicleConfigAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
