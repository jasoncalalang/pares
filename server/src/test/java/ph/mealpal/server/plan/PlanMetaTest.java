package ph.mealpal.server.plan;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.math.BigDecimal;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import ph.mealpal.server.bank.MealBank;

class PlanMetaTest {

    @Test
    void theRequestRoundTripsThroughSessionMetadata() {
        PlanRequest request = new PlanRequest(2087, 2000, Goal.LOSE, List.of("palengke", "sm"));
        Map<String, String> metadata = PlanMeta.write(request, Map.of());

        assertEquals("mealpal", metadata.get("app"));
        assertEquals(Optional.of(new PlanMeta(request, Map.of())), PlanMeta.read(metadata));
    }

    @Test
    void thePricesThePlanWasMadeWithTravelWithIt() {
        PlanRequest request = new PlanRequest(2087, 2000, Goal.LOSE, List.of("palengke"));
        Map<String, String> metadata = PlanMeta.write(request,
                Map.of("rice", new BigDecimal("0.052000"), "egg", new BigDecimal("8.000000")));
        assertEquals("egg:8,rice:0.052", metadata.get("prices1"));

        Map<String, BigDecimal> prices = PlanMeta.read(metadata).orElseThrow().prices();
        assertEquals(new BigDecimal("8"), prices.get("egg"));
        assertEquals(new BigDecimal("0.052"), prices.get("rice"));
    }

    @Test
    void aPriceForEveryIngredientFitsInWhatASessionsMetadataHolds() {
        // 16 pairs, values up to 512 characters. The widest price a numeric(14, 6) column can hold.
        Map<String, BigDecimal> all = new HashMap<>();
        MealBank.fromClasspath("meal-bank.json").ingredients()
                .forEach(i -> all.put(i.id(), new BigDecimal("99999999.999999")));
        Map<String, String> metadata = PlanMeta.write(
                new PlanRequest(2087, 2000, Goal.LOSE, List.of("palengke")), all);
        assertTrue(metadata.size() <= 16, metadata.size() + " pairs");
        metadata.forEach((k, v) -> assertTrue(v.length() <= 512, k + " is " + v.length()));
        assertEquals(all, PlanMeta.read(metadata).orElseThrow().prices());
    }

    @Test
    void damagedPricesAreNotQuietlyReplacedByOthers() {
        Map<String, String> metadata = PlanMeta.write(
                new PlanRequest(2087, 2000, Goal.LOSE, List.of("palengke")), Map.of("egg", BigDecimal.TEN));
        metadata.put("prices1", "egg:ten");
        assertTrue(PlanMeta.read(metadata).isEmpty());
    }

    @Test
    void anotherAppsSessionIsNotAPlan() {
        assertTrue(PlanMeta.read(Map.of("app", "ridgewell")).isEmpty());
        assertTrue(PlanMeta.read(Map.of()).isEmpty());
    }

    @Test
    void damagedMetadataIsNotAPlan() {
        assertTrue(PlanMeta.read(Map.of("app", "mealpal", "targetKcal", "lots", "budgetPhp", "2000",
                "goal", "lose", "storeIds", "palengke")).isEmpty());
        assertTrue(PlanMeta.read(Map.of("app", "mealpal", "targetKcal", "2087", "budgetPhp", "2000",
                "goal", "bulk", "storeIds", "palengke")).isEmpty());
    }

    @Test
    void moreIngredientsThanTheMetadataHoldsIsAFailureNotAShortList() {
        Map<String, BigDecimal> tooMany = new HashMap<>();
        for (int i = 0; i < 400; i++) {
            tooMany.put("ingredient-" + i, new BigDecimal("0.123456"));
        }
        PlanRequest request = new PlanRequest(2087, 2000, Goal.LOSE, List.of("palengke"));
        assertThrows(IllegalStateException.class, () -> PlanMeta.write(request, tooMany));
    }
}
