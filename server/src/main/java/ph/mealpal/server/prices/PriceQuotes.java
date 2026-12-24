package ph.mealpal.server.prices;

import java.math.BigDecimal;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.jboss.logging.Logger;
import ph.mealpal.server.bank.MealBank;
import ph.mealpal.server.plan.Pricing;
import ph.mealpal.server.stores.StoreMap;

/**
 * Prices a plan from the price book: each ingredient at the store the app will list it under, and only
 * from that store's own price. One store's price is never passed off as another's.
 */
public final class PriceQuotes implements Pricing {

    private static final Logger LOG = Logger.getLogger(PriceQuotes.class);

    private final MealBank bank;
    private final StoreMap stores;
    private final PriceBook book;

    public PriceQuotes(MealBank bank, StoreMap stores, PriceBook book) {
        this.bank = bank;
        this.stores = stores;
        this.book = book;
    }

    /** Never throws: when the book cannot be read, a week at the bank's estimates beats no week. */
    @Override
    public Map<String, BigDecimal> forStores(List<String> storeIds) {
        Map<PriceKey, BigDecimal> current;
        try {
            current = book.currentUnitPrices();
        } catch (RuntimeException e) {
            LOG.error("Could not read the price book; planning with the meal bank's estimates", e);
            return Map.of();
        }
        Map<String, BigDecimal> prices = new HashMap<>();
        bank.ingredients().forEach(i -> stores.storeFor(i.kind(), storeIds)
                .map(store -> current.get(new PriceKey(i.id(), store)))
                .ifPresent(price -> prices.put(i.id(), price)));
        return prices;
    }
}
