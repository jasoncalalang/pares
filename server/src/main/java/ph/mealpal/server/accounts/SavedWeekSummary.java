package ph.mealpal.server.accounts;

import java.time.Instant;
import org.eclipse.microprofile.openapi.annotations.media.Schema;
import ph.mealpal.server.plan.PlanRequest;

/**
 * A saved week as the list shows it, without its meals. It carries no price: a week's meals, each rounded,
 * do not add up to its grocery list's total, and the app shows that one.
 */
@Schema(requiredProperties = {"planId", "savedAt", "request"})
public record SavedWeekSummary(String planId, Instant savedAt, PlanRequest request) {}
