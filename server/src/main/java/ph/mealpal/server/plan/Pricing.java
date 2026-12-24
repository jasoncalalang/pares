package ph.mealpal.server.plan;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;

/** What a new plan's ingredients cost today. */
public interface Pricing {

    /**
     * The price of one bank unit of each ingredient whose price is known at the stores the person shops
     * at, by ingredient id. An ingredient left out keeps the meal bank's estimate.
     */
    Map<String, BigDecimal> forStores(List<String> storeIds);
}
