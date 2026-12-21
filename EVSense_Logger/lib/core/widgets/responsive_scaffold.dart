import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/breakpoints.dart';

/// Responsive page container that respects SafeArea, breakpoints,
/// ConstrainedBox(maxWidth: 640) on wide/landscape screens, and scrolling.
class ResponsiveScaffold extends StatelessWidget {
  const ResponsiveScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
    this.scrollable = true,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      bottomNavigationBar: bottomNavigationBar,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPadding = AppBreakpoints.horizontalPadding(
              constraints.maxWidth,
            );
            final content = Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppBreakpoints.expandedContentMaxWidth,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 16,
                  ),
                  child: body,
                ),
              ),
            );

            if (!scrollable) {
              return content;
            }

            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: content,
            );
          },
        ),
      ),
    );
  }
}
