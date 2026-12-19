// Writes the example app's sample 3D models:
//
//   dart run tool/make_cube.dart
//
// example/assets/cube.glb: a 20 cm cube with one colour per face, so its
// orientation is easy to read: +x red, +y green, +z blue, and pale tints on
// the opposite faces.
//
// example/assets/room.glb: a 5 m wide, 3 m tall box seen from inside
// (faces point inward), for `XrKit.setEnvironment`. On the XREAL Aura the
// environment origin is near head height (a floor at y = 0 cut through the
// panels), so the floor is 1.6 m below the origin. Walls use
// strong colours so they show against a lit real room on see-through
// glasses.
//
// Bright colours only: optical see-through glasses such as the XREAL Aura
// add light, so dark colours look transparent.
// Binary glTF 2.0 with positions, normals, vertex colours and indices.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

typedef _V = (double, double, double);

_V _cross(_V a, _V b) => (
  a.$2 * b.$3 - a.$3 * b.$2,
  a.$3 * b.$1 - a.$1 * b.$3,
  a.$1 * b.$2 - a.$2 * b.$1,
);

void main() {
  // (normal, a vector along the face, colour)
  const cubeFaces = <(_V, _V, _V)>[
    ((1, 0, 0), (0, 1, 0), (1.0, 0.25, 0.25)),
    ((-1, 0, 0), (0, 1, 0), (1.0, 0.6, 0.6)),
    ((0, 1, 0), (0, 0, 1), (0.3, 1.0, 0.35)),
    ((0, -1, 0), (0, 0, 1), (0.6, 1.0, 0.65)),
    ((0, 0, 1), (1, 0, 0), (0.3, 0.5, 1.0)),
    ((0, 0, -1), (1, 0, 0), (0.6, 0.7, 1.0)),
  ];
  _writeBox(
    'example/assets/cube.glb',
    'cube',
    cubeFaces,
    half: (0.1, 0.1, 0.1),
    center: (0, 0, 0),
  );

  // Strong wall colours, a pale floor and sky-blue ceiling. Normals are
  // the outward ones; the box is flipped to face inward.
  const roomFaces = <(_V, _V, _V)>[
    ((1, 0, 0), (0, 1, 0), (0.6, 0.35, 1.0)),
    ((-1, 0, 0), (0, 1, 0), (1.0, 0.55, 0.15)),
    ((0, 1, 0), (0, 0, 1), (0.45, 0.75, 1.0)),
    ((0, -1, 0), (0, 0, 1), (0.85, 0.95, 0.85)),
    ((0, 0, 1), (1, 0, 0), (0.2, 0.9, 0.6)),
    ((0, 0, -1), (1, 0, 0), (1.0, 0.85, 0.2)),
  ];
  _writeBox(
    'example/assets/room.glb',
    'room',
    roomFaces,
    half: (2.5, 1.5, 2.5),
    center: (0, -0.1, 0),
    inward: true,
  );
}

/// Writes a box with one colour per face. With [inward], normals point in
/// and triangles wind so the faces are seen from inside.
void _writeBox(
  String path,
  String name,
  List<(_V, _V, _V)> faces, {
  required _V half,
  required _V center,
  bool inward = false,
}) {
  final flip = inward ? -1.0 : 1.0;

  final positions = <double>[];
  final normals = <double>[];
  final colors = <double>[];
  final indices = <int>[];
  for (final (n, u, color) in faces) {
    // v = n x u, so u x v = n and the corners below wind counter-clockwise
    // seen from outside.
    final v = _cross(n, u);
    final base = positions.length ~/ 3;
    for (final (su, sv) in const [(-1, -1), (1, -1), (1, 1), (-1, 1)]) {
      positions.addAll([
        center.$1 + (n.$1 + su * u.$1 + sv * v.$1) * half.$1,
        center.$2 + (n.$2 + su * u.$2 + sv * v.$2) * half.$2,
        center.$3 + (n.$3 + su * u.$3 + sv * v.$3) * half.$3,
      ]);
      normals.addAll([n.$1 * flip, n.$2 * flip, n.$3 * flip]);
      colors.addAll([color.$1, color.$2, color.$3]);
    }
    indices.addAll(
      inward
          ? [base, base + 2, base + 1, base, base + 3, base + 2]
          : [base, base + 1, base + 2, base, base + 2, base + 3],
    );
  }

  final bin = BytesBuilder();
  int addFloats(List<double> values) {
    final offset = bin.length;
    bin.add(Float32List.fromList(values).buffer.asUint8List());
    return offset;
  }

  final posOffset = addFloats(positions);
  final normalOffset = addFloats(normals);
  final colorOffset = addFloats(colors);
  final indexOffset = bin.length;
  bin.add(Uint16List.fromList(indices).buffer.asUint8List());
  while (bin.length % 4 != 0) {
    bin.addByte(0);
  }
  final binBytes = bin.toBytes();
  final vecBytes = 24 * 3 * 4;

  final gltf = {
    'asset': {'version': '2.0', 'generator': 'xr_kit tool/make_cube.dart'},
    'scene': 0,
    'scenes': [
      {
        'nodes': [0],
      },
    ],
    'nodes': [
      {'mesh': 0, 'name': name},
    ],
    'meshes': [
      {
        'name': name,
        'primitives': [
          {
            'attributes': {'POSITION': 0, 'NORMAL': 1, 'COLOR_0': 2},
            'indices': 3,
            'material': 0,
          },
        ],
      },
    ],
    'materials': [
      {
        'name': 'faces',
        'pbrMetallicRoughness': {
          'baseColorFactor': [1, 1, 1, 1],
          'metallicFactor': 0.0,
          'roughnessFactor': 0.6,
        },
      },
    ],
    'buffers': [
      {'byteLength': binBytes.length},
    ],
    'bufferViews': [
      {
        'buffer': 0,
        'byteOffset': posOffset,
        'byteLength': vecBytes,
        'target': 34962,
      },
      {
        'buffer': 0,
        'byteOffset': normalOffset,
        'byteLength': vecBytes,
        'target': 34962,
      },
      {
        'buffer': 0,
        'byteOffset': colorOffset,
        'byteLength': vecBytes,
        'target': 34962,
      },
      {
        'buffer': 0,
        'byteOffset': indexOffset,
        'byteLength': indices.length * 2,
        'target': 34963,
      },
    ],
    'accessors': [
      {
        'bufferView': 0,
        'componentType': 5126,
        'count': 24,
        'type': 'VEC3',
        'min': [center.$1 - half.$1, center.$2 - half.$2, center.$3 - half.$3],
        'max': [center.$1 + half.$1, center.$2 + half.$2, center.$3 + half.$3],
      },
      {'bufferView': 1, 'componentType': 5126, 'count': 24, 'type': 'VEC3'},
      {'bufferView': 2, 'componentType': 5126, 'count': 24, 'type': 'VEC3'},
      {
        'bufferView': 3,
        'componentType': 5123,
        'count': indices.length,
        'type': 'SCALAR',
      },
    ],
  };

  final json = BytesBuilder()..add(utf8.encode(jsonEncode(gltf)));
  while (json.length % 4 != 0) {
    json.addByte(0x20); // spaces pad the JSON chunk
  }
  final jsonBytes = json.toBytes();

  ByteData header(int a, int b, [int? c]) {
    final d = ByteData(c == null ? 8 : 12);
    d.setUint32(0, a, Endian.little);
    d.setUint32(4, b, Endian.little);
    if (c != null) d.setUint32(8, c, Endian.little);
    return d;
  }

  final total = 12 + 8 + jsonBytes.length + 8 + binBytes.length;
  final out = BytesBuilder()
    ..add(header(0x46546C67, 2, total).buffer.asUint8List()) // "glTF", v2
    ..add(header(jsonBytes.length, 0x4E4F534A).buffer.asUint8List()) // JSON
    ..add(jsonBytes)
    ..add(header(binBytes.length, 0x004E4942).buffer.asUint8List()) // BIN
    ..add(binBytes);

  final file = File(path)..createSync(recursive: true);
  file.writeAsBytesSync(out.toBytes());
  stdout.writeln('Wrote ${file.path} (${file.lengthSync()} bytes)');
}
