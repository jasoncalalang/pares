package ph.mealpal.server.prices;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.JsonNodeFactory;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.util.ArrayList;
import java.util.List;

/**
 * The price checker's prices.json, read leniently: the file must be a JSON object with a
 * {@code prices} list, but each line is kept as written so that one bad line is rejected on its own
 * instead of sinking the run. The one change is to characters Postgres cannot store (NUL and half a
 * surrogate pair), which become U+FFFD: a single one would fail the insert and lose the week.
 */
public record PriceReport(List<JsonNode> prices) {

    private static final ObjectMapper JSON = new ObjectMapper();

    public static PriceReport parse(String json) {
        JsonNode root;
        try {
            root = JSON.readTree(json);
        } catch (JsonProcessingException e) {
            throw new IllegalArgumentException("The price report is not JSON: " + e.getOriginalMessage(), e);
        }
        if (root == null || !root.isObject()) {
            throw new IllegalArgumentException("The price report must be a JSON object.");
        }
        JsonNode prices = root.get("prices");
        if (prices == null || !prices.isArray()) {
            throw new IllegalArgumentException("prices must be a list.");
        }
        List<JsonNode> lines = new ArrayList<>();
        prices.forEach(line -> lines.add(storable(line)));
        return new PriceReport(List.copyOf(lines));
    }

    private static JsonNode storable(JsonNode node) {
        JsonNodeFactory make = JsonNodeFactory.instance;
        if (node.isTextual()) {
            return make.textNode(storable(node.textValue()));
        }
        if (node.isArray()) {
            ArrayNode out = make.arrayNode();
            node.forEach(item -> out.add(storable(item)));
            return out;
        }
        if (node.isObject()) {
            ObjectNode out = make.objectNode();
            node.properties().forEach(field -> out.set(storable(field.getKey()), storable(field.getValue())));
            return out;
        }
        return node;
    }

    private static String storable(String text) {
        StringBuilder out = new StringBuilder(text.length());
        text.codePoints().forEach(c -> {
            boolean halfPair = c >= Character.MIN_SURROGATE && c <= Character.MAX_SURROGATE;
            out.appendCodePoint(c == 0 || halfPair ? 0xFFFD : c);
        });
        return out.toString();
    }
}
