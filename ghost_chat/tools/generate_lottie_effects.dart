import 'dart:io';
import 'dart:convert';

Future<void> main() async {
  final outDir = Directory('assets/lottie/effects');
  await outDir.create(recursive: true);

  final effects = [
    {'name': 'sparkle',     'desc': 'Sparkle particles',   'color': [1.0, 0.9, 0.2]},
    {'name': 'fire',        'desc': 'Fire flames',         'color': [1.0, 0.4, 0.1]},
    {'name': 'snow',        'desc': 'Falling snowflakes',  'color': [0.9, 0.95, 1.0]},
    {'name': 'hearts',      'desc': 'Floating hearts',     'color': [1.0, 0.2, 0.4]},
    {'name': 'stars',       'desc': 'Twinkling stars',     'color': [1.0, 1.0, 0.5]},
    {'name': 'confetti',    'desc': 'Confetti explosion',  'color': [0.8, 0.2, 0.9]},
    {'name': 'bubbles',     'desc': 'Rising bubbles',      'color': [0.2, 0.7, 1.0]},
    {'name': 'lightning',   'desc': 'Lightning bolts',     'color': [0.9, 0.9, 0.2]},
    {'name': 'magic',       'desc': 'Magic sparkles',      'color': [0.6, 0.2, 1.0]},
    {'name': 'rain',        'desc': 'Falling rain',        'color': [0.4, 0.6, 1.0]},
    {'name': 'butterflies', 'desc': 'Flying butterflies',  'color': [0.9, 0.5, 0.9]},
    {'name': 'sakura',      'desc': 'Cherry blossoms',     'color': [1.0, 0.7, 0.8]},
    {'name': 'coins',       'desc': 'Gold coins',          'color': [1.0, 0.8, 0.1]},
    {'name': 'fireworks',   'desc': 'Fireworks burst',     'color': [1.0, 0.3, 0.5]},
    {'name': 'aurora',      'desc': 'Aurora borealis',     'color': [0.2, 1.0, 0.7]},
  ];

  for (final effect in effects) {
    final name = effect['name'] as String;
    final color = effect['color'] as List;
    final lottie = buildLottieAnimation(name, color[0] as double, color[1] as double, color[2] as double);
    final file = File('assets/lottie/effects/$name.json');
    await file.writeAsString(jsonEncode(lottie));
    print('OK $name.json');
  }
  print('Done. Lottie effects written to assets/lottie/effects/');
}

Map<String, dynamic> buildLottieAnimation(String name, double r, double g, double b) {
  // Minimal valid Lottie v5 animation: single looping layer with a pulsing ellipse
  return {
    'v': '5.7.4',
    'fr': 30,
    'ip': 0,
    'op': 90,
    'w': 512,
    'h': 512,
    'nm': name,
    'ddd': 0,
    'assets': [],
    'layers': [
      {
        'ddd': 0,
        'ind': 1,
        'ty': 4,
        'nm': name,
        'sr': 1,
        'ks': {
          'o': {'a': 1, 'k': [
            {'t': 0,  's': [0],   'e': [100], 'i': {'x': [0.5], 'y': [0.5]}, 'o': {'x': [0.5], 'y': [0.5]}},
            {'t': 45, 's': [100], 'e': [0],   'i': {'x': [0.5], 'y': [0.5]}, 'o': {'x': [0.5], 'y': [0.5]}},
            {'t': 90, 's': [0]}
          ]},
          'r': {'a': 1, 'k': [
            {'t': 0,  's': [0],   'e': [360], 'i': {'x': [0.5], 'y': [0.5]}, 'o': {'x': [0.5], 'y': [0.5]}},
            {'t': 90, 's': [360]}
          ]},
          'p': {'a': 0, 'k': [256, 256, 0]},
          'a': {'a': 0, 'k': [0, 0, 0]},
          's': {'a': 1, 'k': [
            {'t': 0,  's': [50, 50, 100],  'e': [120, 120, 100], 'i': {'x': [0.5, 0.5, 0.5], 'y': [0.5, 0.5, 0.5]}, 'o': {'x': [0.5, 0.5, 0.5], 'y': [0.5, 0.5, 0.5]}},
            {'t': 45, 's': [120, 120, 100],'e': [50,  50,  100], 'i': {'x': [0.5, 0.5, 0.5], 'y': [0.5, 0.5, 0.5]}, 'o': {'x': [0.5, 0.5, 0.5], 'y': [0.5, 0.5, 0.5]}},
            {'t': 90, 's': [50,  50,  100]}
          ]}
        },
        'ao': 0,
        'shapes': [
          {
            'ty': 'el',
            'nm': 'Ellipse',
            'p': {'a': 0, 'k': [0, 0]},
            's': {'a': 0, 'k': [200, 200]}
          },
          {
            'ty': 'fl',
            'nm': 'Fill',
            'o': {'a': 0, 'k': 100},
            'c': {'a': 0, 'k': [r, g, b, 1]},
            'r': 1
          }
        ],
        'ip': 0,
        'op': 90,
        'st': 0,
        'bm': 0
      }
    ]
  };
}
