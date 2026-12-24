package ph.mealpal.server.stores;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.io.InputStream;
import java.io.UncheckedIOException;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import ph.mealpal.server.bank.Ingredient.Kind;

/**
 * Where a person buys each kind of ingredient. This is the app's own rule (groceryListFor in
 * lib/src/plan/grocery.dart), kept here so that an ingredient is priced at the store the app lists it
 * under. The app's test/stores/server_stores_parity_test.dart fails when the two part ways.
 */
public final class StoreMap {

    private record Store(String id, String type) {}

    /** The stores in the order the app lists them, and for each kind the store types that sell it, most natural first. */
    private record File(List<Store> stores, Map<String, List<String>> sells) {}

    private static final ObjectMapper JSON = new ObjectMapper();

    private final File file;

    private StoreMap(File file) {
        for (Kind kind : Kind.values()) {
            if (!file.sells().containsKey(kind.json())) {
                throw new IllegalStateException("The store map does not say who sells " + kind.json() + ".");
            }
        }
        this.file = file;
    }

    public static StoreMap fromClasspath(String resource) {
        try (InputStream in = StoreMap.class.getClassLoader().getResourceAsStream(resource)) {
            if (in == null) {
                throw new IllegalStateException("No store map at classpath:" + resource);
            }
            return new StoreMap(JSON.readValue(in, File.class));
        } catch (IOException e) {
            throw new UncheckedIOException("Could not read the store map " + resource, e);
        }
    }

    static StoreMap fromJson(String json) {
        try {
            return new StoreMap(JSON.readValue(json, File.class));
        } catch (IOException e) {
            throw new UncheckedIOException("Could not read the store map", e);
        }
    }

    /** The picked store an ingredient of this kind is bought at; empty when none of them sells it. */
    public Optional<String> storeFor(Kind kind, Collection<String> pickedStoreIds) {
        for (String type : file.sells().get(kind.json())) {
            for (Store store : file.stores()) {
                if (store.type().equals(type) && pickedStoreIds.contains(store.id())) {
                    return Optional.of(store.id());
                }
            }
        }
        return Optional.empty();
    }
}
