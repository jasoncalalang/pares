import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'data/sample_planner.dart';
import 'data/sample_week.dart';
import 'data/shopping_stops.dart';
import 'design_system/design_system.dart';
import 'screens/body_stats_screen.dart';
import 'screens/daily_target_screen.dart';
import 'screens/grocery_list_screen.dart';
import 'screens/sign_in_sheet.dart';
import 'screens/this_week_screen.dart';
import 'screens/welcome_screen.dart';
import 'screens/where_you_shop_screen.dart';
import 'screens/your_weeks_screen.dart';
import 'mealpal_ph.dart';
import 'state/account_controller.dart';
import 'state/phone_session_store.dart';
import 'state/plan_draft.dart';
import 'state/saved_weeks_controller.dart';
import 'state/week_plan_controller.dart';

/// The planner the app was built for: the MealPal server when
/// `--dart-define=MEALPAL_SERVER_URL=...` was given (with an optional
/// `MEALPAL_APP_KEY`), else the local sample bank, which needs no server.
///
/// A release build refuses a URL that is not https: the app's HTTP goes
/// through dart:io sockets, which neither Android's cleartext setting nor
/// iOS App Transport Security gate, so this check is the only guard.
Planner plannerFor({
  required String serverUrl,
  String appKey = '',
  bool release = kReleaseMode,
}) {
  if (serverUrl.isEmpty) return SamplePlanner();
  return HttpPlanner(
    _address(serverUrl, 'MEALPAL_SERVER_URL', release: release),
    appKey: appKey,
  );
}

Uri _address(String url, String name, {required bool release}) {
  final address = Uri.parse(url);
  if (release && address.scheme != 'https') {
    throw ArgumentError.value(url, name, 'a release build needs an https URL');
  }
  return address;
}

/// What accounts and saved weeks need from outside the app.
class Accounts {
  const Accounts({
    required this.auth,
    required this.weeks,
    required this.store,
  });

  final AuthService auth;
  final SavedWeeks weeks;
  final SessionStore store;
}

/// Accounts, when the app was built with the sign-in service's address and
/// public key (`MEALPAL_AUTH_URL`, `MEALPAL_AUTH_KEY`) on top of the MealPal
/// server; null when it was built with neither, and then nothing in the app
/// can be saved. Release builds are held to https as in [plannerFor].
Accounts? accountsFor({
  required String serverUrl,
  required String authUrl,
  required String authKey,
  String appKey = '',
  bool release = kReleaseMode,
}) {
  if (authUrl.isEmpty && authKey.isEmpty) return null;
  if (authUrl.isEmpty || authKey.isEmpty || serverUrl.isEmpty) {
    throw ArgumentError(
      'accounts need MEALPAL_SERVER_URL, MEALPAL_AUTH_URL and '
      'MEALPAL_AUTH_KEY together',
    );
  }
  final service = _address(authUrl, 'MEALPAL_AUTH_URL', release: release);
  // Supabase shows a project's address without it, and then every call would
  // be a 404 that reads as "sign-in is not working".
  if (!service.path.endsWith('/auth/v1')) {
    throw ArgumentError.value(
      authUrl,
      'MEALPAL_AUTH_URL',
      'must end in /auth/v1',
    );
  }
  return Accounts(
    auth: SupabaseAuth(service, apiKey: authKey),
    weeks: HttpSavedWeeks(
      _address(serverUrl, 'MEALPAL_SERVER_URL', release: release),
      appKey: appKey,
    ),
    store: PhoneSessionStore(),
  );
}

/// MealPal PH app root. The flow opens on Welcome; one [PlanDraft] lives
/// for the whole flow and is handed to every screen; screens navigate with
/// plain pushes and fade between each other the way the mockups' view
/// transitions do. The week comes from a [Planner] through one
/// [WeekPlanController]: the server when the app is built with a server
/// URL, else the local sample bank. The grocery list is built from the
/// controller's current week and the draft's picked stores, so it follows
/// every swap. With [Accounts], a week can be kept and opened again from
/// Your weeks.
class MealPalApp extends StatelessWidget {
  const MealPalApp({super.key, this.planner, this.accounts});

  /// Override the build-time choices; tests pass fakes.
  final Planner? planner;
  final Accounts? accounts;

  static const _serverUrl = String.fromEnvironment('MEALPAL_SERVER_URL');
  static const _appKey = String.fromEnvironment('MEALPAL_APP_KEY');

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MealPal PH',
      debugShowCheckedModeBanner: false,
      theme: MpTheme.light(),
      home: _Flow(
        planner: planner ?? plannerFor(serverUrl: _serverUrl, appKey: _appKey),
        accounts:
            accounts ??
            accountsFor(
              serverUrl: _serverUrl,
              appKey: _appKey,
              authUrl: const String.fromEnvironment('MEALPAL_AUTH_URL'),
              authKey: const String.fromEnvironment('MEALPAL_AUTH_KEY'),
            ),
      ),
    );
  }
}

class _Flow extends StatefulWidget {
  const _Flow({required this.planner, required this.accounts});

  final Planner planner;
  final Accounts? accounts;

  @override
  State<_Flow> createState() => _FlowState();
}

class _FlowState extends State<_Flow> {
  final PlanDraft _draft = PlanDraft();
  AccountController? _account;
  SavedWeeksController? _saved;
  late final WeekPlanController _plan;

  /// Drives a week opened from Your weeks, unless that is the plan being
  /// made. Kept after the week is left, so that a swap still running there
  /// is saved when it is done.
  WeekPlanController? _opened;
  Route<void>? _openedRoute;
  Route<void>? _yourWeeksRoute;

  /// The first step of the plan being made.
  Route<void>? _planRoute;

  @override
  void initState() {
    super.initState();
    final accounts = widget.accounts;
    if (accounts != null) {
      final account = _account = AccountController(
        accounts.auth,
        accounts.store,
      )..addListener(_accountChanged);
      _saved = SavedWeeksController(account, accounts.weeks)
        ..onPlanGone = (planId) {
          _plan.planGone(planId);
          _opened?.planGone(planId);
        };
      unawaited(account.restore());
    }
    _plan = _controller();
  }

  WeekPlanController _controller() =>
      WeekPlanController(widget.planner, onWeekChanged: _saved?.weekChanged);

  @override
  void dispose() {
    _opened?.dispose();
    _plan.dispose();
    _saved?.dispose();
    _account?.dispose();
    _draft.dispose();
    super.dispose();
  }

  /// Someone signed out, here or by the service, has no weeks to look at.
  /// A plan being made needs no account and stays.
  void _accountChanged() {
    if (_account!.isSignedIn) return;
    final yourWeeks = _yourWeeksRoute;
    if (yourWeeks != null && yourWeeks.isActive) {
      if (_planRoute?.isActive ?? false) {
        // Started from Your weeks, which is under it.
        Navigator.of(context).removeRoute(yourWeeks);
      } else {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
    _letGoOfOpened();
  }

  /// Disposes [_opened] once its screen is off the navigator: until then the
  /// screen fading out may still listen to it.
  void _letGoOfOpened() {
    final controller = _opened;
    if (controller == null) return;
    _opened = null;
    final route = _openedRoute;
    if (route is TransitionRoute<void> && route.isActive) {
      unawaited(route.completed.whenComplete(controller.dispose));
    } else {
      controller.dispose();
    }
  }

  Future<void> _signIn(BuildContext context) async {
    if (await showSignIn(context, _account!) && context.mounted) {
      _showYourWeeks(context);
    }
  }

  /// Keeps the plan, after signing in where that is needed. Someone who
  /// closes the sheet without signing in has changed their mind.
  Future<void> _save(BuildContext context, String planId) async {
    if (!_account!.isSignedIn && !await showSignIn(context, _account!)) return;
    await _saved!.save(planId);
  }

  void _showYourWeeks(BuildContext context) =>
      _yourWeeksRoute = _push(context, Builder(builder: _yourWeeks));

  void _open(BuildContext context, SavedWeek week) {
    // One controller a plan, so that a swap still running is not lost.
    if (_opened?.planId != week.planId) _letGoOfOpened();
    final controller = _plan.planId == week.planId
        ? _plan
        : _opened ??= _controller();
    controller.open(week);
    _openedRoute = _push(
      context,
      Builder(builder: (context) => _savedWeek(context, controller, week)),
    );
  }

  Route<void> _push(BuildContext context, Widget screen) {
    final route = _fade(context, screen);
    unawaited(Navigator.of(context).push(route));
    return route;
  }

  Route<void> _fade(BuildContext context, Widget screen) {
    return PageRouteBuilder<void>(
      transitionDuration: MpMotion.of(context, MpMotion.select),
      reverseTransitionDuration: MpMotion.of(context, MpMotion.select),
      pageBuilder: (_, _, _) => screen,
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }

  void _startPlan(BuildContext context) =>
      _planRoute = _push(context, Builder(builder: _bodyStats));

  Widget _bodyStats(BuildContext context) => BodyStatsScreen(
    draft: _draft,
    onBack: () => Navigator.of(context).pop(),
    onNext: () => _push(context, Builder(builder: _dailyTarget)),
  );

  Widget _dailyTarget(BuildContext context) => DailyTargetScreen(
    draft: _draft,
    onBack: () => Navigator.of(context).pop(),
    onNext: () => _push(context, Builder(builder: _whereYouShop)),
  );

  Widget _whereYouShop(BuildContext context) => WhereYouShopScreen(
    draft: _draft,
    onBack: () => Navigator.of(context).pop(),
    onNext: () {
      // An unchanged brief keeps the plan; a changed one rebuilds it.
      _plan.build(_draft.brief);
      _push(context, Builder(builder: _thisWeek));
    },
  );

  Widget _thisWeek(BuildContext context) => ThisWeekScreen(
    draft: _draft,
    controller: _plan,
    onBack: () => Navigator.of(context).pop(),
    onGrocery: () => _push(context, Builder(builder: _groceries)),
    saved: _saved,
    onSave: (planId) => _save(context, planId),
  );

  Widget _groceries(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_plan, _draft]),
    builder: (context, _) => _list(
      context,
      _plan,
      storeIds: _draft.selectedStoreIds,
      budgetPhp: _draft.weeklyBudgetPhp,
    ),
  );

  Widget _yourWeeks(BuildContext context) => YourWeeksScreen(
    account: _account!,
    weeks: _saved!,
    onBack: () => Navigator.of(context).pop(),
    onOpen: (week) => _open(context, week),
    onStart: () => _startPlan(context),
  );

  Widget _savedWeek(
    BuildContext context,
    WeekPlanController controller,
    SavedWeek week,
  ) => ThisWeekScreen(
    draft: _draft,
    controller: controller,
    savedAt: week.savedAt,
    onBack: () => Navigator.of(context).pop(),
    onGrocery: () => _push(
      context,
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _list(
          context,
          controller,
          storeIds: week.brief.storeIds.toSet(),
          budgetPhp: week.brief.budgetPhp,
          backLabel: 'SAVED WEEK',
        ),
      ),
    ),
    saved: _saved,
    onSave: (planId) => _save(context, planId),
  );

  Widget _list(
    BuildContext context,
    WeekPlanController controller, {
    required Set<String> storeIds,
    required int budgetPhp,
    String backLabel = 'THIS WEEK',
  }) => GroceryListScreen(
    list: groceryListFor(
      week: controller.week ?? const [],
      stops: shoppingStopsFor(storeIds),
      budgetPhp: budgetPhp,
    ),
    backLabel: backLabel,
    onBack: () => Navigator.of(context).pop(),
  );

  @override
  Widget build(BuildContext context) {
    return WelcomeScreen(
      exampleDay: sampleWeek().first,
      onStart: () => _startPlan(context),
      account: _account,
      onSignIn: () => _signIn(context),
      onYourWeeks: () => _showYourWeeks(context),
    );
  }
}
