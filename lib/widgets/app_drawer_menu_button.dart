import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'app_drawer.dart';

class AppDrawerMenuButton extends StatelessWidget {
  const AppDrawerMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Navigation menu',
      icon: const Icon(Icons.menu_rounded),
      onPressed: () {
        final size = MediaQuery.of(context).size;
        final width = math.min(320.0, size.width - 24);
        final height = math.min(700.0, size.height - 100);

        showDialog<void>(
          context: context,
          barrierDismissible: true,
          barrierColor: Colors.black26,
          builder: (dialogContext) {
            return Dialog(
              alignment: Alignment.topLeft,
              insetPadding: const EdgeInsets.only(
                left: 12,
                top: 72,
                right: 12,
                bottom: 12,
              ),
              backgroundColor: Colors.transparent,
              elevation: 12,
              child: SizedBox(
                width: width,
                height: height,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: const AppDrawer(),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
