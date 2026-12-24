/// MealPal PH domain core: Philippine-first store catalog, peso currency,
/// calorie-target math, and the clients of the planner and the sign-in service.
///
/// Pure Dart with no Flutter dependency, so the Flutter app, background jobs
/// and tests can all reuse it.
library;

export 'src/account/auth.dart';
export 'src/account/supabase_auth.dart';
export 'src/locale/currency.dart';
export 'src/locale/dates.dart';
export 'src/nutrition/calorie_target.dart';
export 'src/nutrition/macro_split.dart';
export 'src/plan/plan_models.dart';
export 'src/plan/grocery.dart';
export 'src/plan/http_planner.dart';
export 'src/plan/http_saved_weeks.dart';
export 'src/plan/plan_json.dart';
export 'src/plan/planner.dart';
export 'src/plan/saved_weeks.dart';
export 'src/stores/catalog.dart';
