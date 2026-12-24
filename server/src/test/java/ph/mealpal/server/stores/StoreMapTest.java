package ph.mealpal.server.stores;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.bank.Ingredient.Kind;

/** test/stores/server_stores_parity_test.dart holds the shipped map to the app's own grocery list. */
class StoreMapTest {

    private final StoreMap stores = StoreMap.fromClasspath("stores.json");

    @Test
    void eachKindGoesToThePickedStoreThatMostNaturallySellsIt() {
        List<String> picked = List.of("palengke", "puregold", "sari-sari");
        assertEquals(Optional.of("palengke"), stores.storeFor(Kind.MEAT, picked));
        assertEquals(Optional.of("puregold"), stores.storeFor(Kind.GRAIN, picked));
    }

    @Test
    void amongStoresOfOneTypeTheFirstTheAppListsWinsWhateverOrderTheyArriveIn() {
        assertEquals(Optional.of("sm-supermarket"), stores.storeFor(Kind.GRAIN, List.of("puregold", "sm-supermarket")));
        assertEquals(Optional.of("sm-supermarket"), stores.storeFor(Kind.GRAIN, List.of("sm-supermarket", "puregold")));
    }

    @Test
    void nothingIsBoughtWhereItIsNotSold() {
        assertEquals(Optional.empty(), stores.storeFor(Kind.MEAT, List.of("sari-sari")));
        assertEquals(Optional.empty(), stores.storeFor(Kind.MEAT, List.of("a-store-from-a-later-app")));
        assertEquals(Optional.empty(), stores.storeFor(Kind.MEAT, List.of()));
    }

    @Test
    void aMapThatLeavesAKindOutIsRefused() {
        IllegalStateException missing = assertThrows(IllegalStateException.class,
                () -> StoreMap.fromJson("{\"stores\": [], \"sells\": {}}"));
        assertTrue(missing.getMessage().contains("meat"), missing.getMessage());
    }
}
