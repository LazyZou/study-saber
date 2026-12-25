import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:saber/components/navbar/responsive_navbar.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/main.dart';
import 'package:saber/pages/home/home.dart';

void main() {
  group('Home study tab', () {
    test('study is a first-class home destination matching the navbar', () {
      expect(HomePage.subpages, contains(HomePage.studySubpage));
      expect(HomePage.subpages.length, HomeRoutes.routes.length);
      final index = HomeRoutes.routes.indexWhere(
        (route) => route.destination.label == '学习库',
      );
      expect(index, isNonNegative);
      expect(index, HomePage.subpages.indexOf(HomePage.studySubpage));
      expect(
        HomeRoutes.routes[index].path,
        pathToFunction(RoutePaths.home)({'subpage': HomePage.studySubpage}),
      );
    });

    for (final layout in [LayoutSize.phone, LayoutSize.tablet]) {
      testWidgets(
        'tapping the main-nav study icon opens the study page (${layout.name})',
        (tester) async {
          FlavorConfig.setup();
          stows.sentryConsent.value = .granted;
          stows.layoutSize.value = layout;

          final router = GoRouter(
            initialLocation: App.initialLocation,
            routes: [
              GoRoute(
                path: '/home/study',
                builder: (context, state) => const Scaffold(
                  body: Center(child: Text('STUDY_PAGE_STUB')),
                ),
              ),
              GoRoute(
                path: RoutePaths.home,
                builder: (context, state) => HomePage(
                  subpage:
                      state.pathParameters['subpage'] ?? HomePage.recentSubpage,
                  path: state.uri.queryParameters['path'],
                ),
              ),
            ],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            MaterialApp.router(
              title: 'Saber',
              routeInformationProvider: router.routeInformationProvider,
              routeInformationParser: router.routeInformationParser,
              routerDelegate: router.routerDelegate,
            ),
          );
          await tester.pump();
          expect(find.byIcon(Icons.school), findsOneWidget);
          await tester.tap(find.byIcon(Icons.school));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(find.text('STUDY_PAGE_STUB'), findsOneWidget);
          expect(find.text('学习库'), findsOneWidget);
        },
      );
    }
  });
}
