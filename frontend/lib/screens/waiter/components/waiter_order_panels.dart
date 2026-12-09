import 'package:dine_master/core/theme/app_colors.dart';
import 'package:flutter/material.dart';

class WaiterOrderPanels extends StatelessWidget {
  const WaiterOrderPanels({
    super.key,
    required this.menu,
    required this.cart,
  });

  final Widget menu;
  final Widget cart;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) {
          return DefaultTabController(
            length: 2,
            child: Column(
              children: [
                const TabBar(
                  labelColor: AppColors.primary,
                  unselectedLabelColor: Colors.grey,
                  indicatorColor: AppColors.primary,
                  tabs: [
                    Tab(icon: Icon(Icons.restaurant_menu), text: 'Menu'),
                    Tab(
                      icon: Icon(Icons.shopping_cart_outlined),
                      text: 'Cart',
                    ),
                  ],
                ),
                Expanded(
                  child: TabBarView(children: [menu, cart]),
                ),
              ],
            ),
          );
        }

        return Row(
          children: [
            Expanded(flex: 5, child: menu),
            Expanded(flex: 3, child: cart),
          ],
        );
      },
    );
  }
}
