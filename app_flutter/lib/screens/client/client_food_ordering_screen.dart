import 'package:flutter/material.dart';

import 'client_store_ordering_screen.dart';

class ClientFoodOrderingScreen extends StatelessWidget {
  const ClientFoodOrderingScreen({super.key});

  @override
  Widget build(BuildContext context) => const ClientStoreOrderingScreen(
    storeType: 'food',
    copy: ClientStoreOrderingCopy.food,
  );
}
