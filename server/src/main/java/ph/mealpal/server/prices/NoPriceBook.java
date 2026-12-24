package ph.mealpal.server.prices;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;

/** The price book of a server that has no database: no prices to plan with, and nowhere to put a run. */
public final class NoPriceBook implements PriceBook {

    @Override
    public Map<PriceKey, BigDecimal> currentUnitPrices() {
        return Map.of();
    }

    @Override
    public boolean record(String sessionId, LocalDate runOn, List<Observation> observations) {
        throw new IllegalStateException("mealpal.prices.database-url is not set, so run " + sessionId
                + " cannot be recorded");
    }
}
