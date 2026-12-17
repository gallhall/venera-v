part of 'settings_page.dart';

class DebugPage extends StatefulWidget {
  const DebugPage({super.key});

  @override
  State<DebugPage> createState() => DebugPageState();
}

class DebugPageState extends State<DebugPage> {
  final controller = TextEditingController();

  var result = "";

  @override
  Widget build(BuildContext context) {
    return AppContentWidth(maxWidth: 800, child: SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Advanced settings".tl)),
        _SettingsGroup(
          children: [
            _CallbackSetting(
              title: "Reload Configs".tl,
              actionTitle: "Reload".tl,
              callback: () {
                ComicSourceManager().reload();
              },
            ),
            _CallbackSetting(
              title: "Open Log".tl,
              callback: () {
                context.to(() => const LogsPage());
              },
              actionTitle: 'Open'.tl,
            ),
            _CallbackSetting(
              title: "Video Player Test".tl,
              callback: () {
                context.to(() => const VideoTestPage());
              },
              actionTitle: 'Open'.tl,
            ),
            _SwitchSetting(
              title: "Ignore Certificate Errors".tl,
              settingKey: "ignoreBadCertificate",
            ),
            Column(
                children: [
                  const SizedBox(height: 8),
                  Text(
                    "JS Evaluator",
                    style: ts.s16,
                  ).toAlign(Alignment.centerLeft).paddingLeft(16),
                  Container(
                    width: double.infinity,
                    height: 200,
                    margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                    child: TextField(
                      controller: controller,
                      maxLines: null,
                      expands: true,
                      textAlign: TextAlign.start,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.all(8),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      try {
                        var res = JsEngine().runCode(controller.text, "<debug>");
                        setState(() {
                          result = res.toString();
                        });
                      } catch (e) {
                        setState(() {
                          result = e.toString();
                        });
                      }
                    },
                    child: const Text("Run"),
                  ).toAlign(Alignment.centerRight).paddingRight(16),
                  Text(
                    "Result",
                    style: ts.s16,
                  ).toAlign(Alignment.centerLeft).paddingLeft(16),
                  Container(
                    width: double.infinity,
                    height: 200,
                    margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                    decoration: BoxDecoration(
                      border: Border.all(color: context.colorScheme.outline),
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                    ),
                    child: SingleChildScrollView(
                      child: Text(result).paddingAll(4),
                    ),
                  ),
                ],
              ),
          ],
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: context.padding.bottom + 16),
        ),
      ],
    ));
  }
}
