package ph.mealpal.server.accounts;

import java.time.Instant;
import org.eclipse.microprofile.openapi.annotations.media.Schema;
import ph.mealpal.server.plan.PlanRequest;
import ph.mealpal.server.plan.WeekPlan;

/** A week someone kept: when they first saved it, what it was planned from, and its meals as they were saved. */
@Schema(requiredProperties = {"planId", "savedAt", "request", "week"})
public record SavedWeek(String planId, Instant savedAt, PlanRequest request, WeekPlan week) {}
