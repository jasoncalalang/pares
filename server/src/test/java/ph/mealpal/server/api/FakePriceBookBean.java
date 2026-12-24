package ph.mealpal.server.api;

import io.quarkus.test.Mock;
import jakarta.inject.Singleton;
import ph.mealpal.server.prices.FakePriceBook;

/** Replaces the database in @QuarkusTest. Singleton, so tests read its fields directly. */
@Mock
@Singleton
public class FakePriceBookBean extends FakePriceBook {}
