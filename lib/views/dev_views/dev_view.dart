import 'package:flutter/material.dart';
import 'package:tekken_cheat_sheet/views/dev_views/export_db_view.dart';
import 'package:tekken_cheat_sheet/widgets/custom_appbar.dart';
import '../../models/page_type_model.dart';
import 'db_explorer_view.dart';

class DevView extends StatefulWidget {
  const DevView({super.key});

  @override
  State<DevView> createState() => _DevViewState();
}

class _DevViewState extends State<DevView> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final bgGradient = const LinearGradient(
      colors: [Color.fromRGBO(5, 11, 32, 1), Color.fromRGBO(3, 36, 101, 1)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
    return Scaffold(
      extendBody: true,
      appBar: customAppBar(PageType.characterDetail, 'DEV VIEW', context),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(gradient: bgGradient),
        child: Column(
          children: [
            TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const DBExplorerView()),
                );
              },
              child: const Text(
                'Database',
                style: TextStyle(fontSize: 20, color: Colors.white),
              ),
            ),
            TextButton(
              onPressed: () async {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => ExportDbView(isGod: true)),
                );
              },
              child: const Text(
                'Update default database',
                style: TextStyle(fontSize: 20, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
