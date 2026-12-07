import 'package:flutter/widgets.dart';

/// Fonksiyon içinde oluşturulup bir diyaloğa verilen controller'ları,
/// diyalog rotası gerçekten ağaçtan kalktığında (kapanış animasyonu bittikten
/// sonra) serbest bırakır.
///
/// `await showDialog(...)` pop anında tamamlanır; hemen ardından
/// `controller.dispose()` çağırmak, kapanış animasyonu sırasında hâlâ çizilen
/// `TextField`'ın "disposed controller" hatası vermesine yol açar.
class OwnedControllers extends StatefulWidget {
  final List<ChangeNotifier> controllers;
  final Widget child;

  const OwnedControllers({
    super.key,
    required this.controllers,
    required this.child,
  });

  @override
  State<OwnedControllers> createState() => _OwnedControllersState();
}

class _OwnedControllersState extends State<OwnedControllers> {
  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
