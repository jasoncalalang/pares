package ph.mealpal.server.prices;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.bank.MealBank;
import ph.mealpal.server.stores.StoreMap;

class PriceQuotesTest {

    private final FakePriceBook book = new FakePriceBook();
    private final PriceQuotes quotes = new PriceQuotes(MealBank.fromClasspath("meal-bank.json"),
            StoreMap.fromClasspath("stores.json"), book);

    private void seen(String ingredient, String store, String unitPrice) {
        book.prices.put(new PriceKey(ingredient, store), new BigDecimal(unitPrice));
    }

    @Test
    void eachIngredientIsPricedAtTheStoreTheAppWillListItUnder() {
        seen("pork", "palengke", "0.34");
        seen("pork", "puregold", "0.39");
        seen("rice", "palengke", "0.048");
        seen("rice", "puregold", "0.055");
        assertEquals(Map.of("pork", new BigDecimal("0.34"), "rice", new BigDecimal("0.055")),
                quotes.forStores(List.of("palengke", "puregold")));
        assertEquals(Map.of("pork", new BigDecimal("0.34"), "rice", new BigDecimal("0.048")),
                quotes.forStores(List.of("palengke")));
    }

    @Test
    void anotherStoresPriceIsNeverBorrowed() {
        seen("pork", "palengke", "0.34");
        assertEquals(Map.of(), quotes.forStores(List.of("puregold")));
        assertEquals(Map.of(), quotes.forStores(List.of("sari-sari")), "a corner store sells no fresh meat");
    }

    @Test
    void anIngredientTheBankHasDroppedIsLeftOut() {
        seen("durian", "palengke", "0.2");
        assertEquals(Map.of(), quotes.forStores(List.of("palengke")));
    }

    @Test
    void aBookThatCannotBeReadCostsThePersonNothingButTheFreshPrices() {
        seen("pork", "palengke", "0.34");
        book.failure = new IllegalStateException("database is down");
        assertEquals(Map.of(), quotes.forStores(List.of("palengke")));
    }
}
