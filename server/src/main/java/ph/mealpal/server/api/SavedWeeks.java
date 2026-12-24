package ph.mealpal.server.api;

import java.util.List;
import org.eclipse.microprofile.openapi.annotations.media.Schema;
import ph.mealpal.server.accounts.SavedWeekSummary;

@Schema(requiredProperties = "weeks")
public record SavedWeeks(List<SavedWeekSummary> weeks) {}
