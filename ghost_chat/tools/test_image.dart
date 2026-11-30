import 'dart:io';

void main() {
  stderr.writeln('Testing output...');
  print('Testing print...');
  
  final file = File('assets/images/ghostech_logo.png');
  if (file.existsSync()) {
    stderr.writeln('Logo file exists!');
    final size = file.lengthSync();
    stderr.writeln('Size: $size bytes');
  } else {
    stderr.writeln('Logo file NOT found');
  }
}
