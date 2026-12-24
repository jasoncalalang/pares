package ph.mealpal.server.api;

import io.quarkus.test.Mock;
import jakarta.inject.Singleton;
import java.util.Map;
import java.util.UUID;
import ph.mealpal.server.accounts.AccountsUnavailable;
import ph.mealpal.server.accounts.InvalidToken;
import ph.mealpal.server.accounts.SignIns;

/** Two people, by name, in place of Supabase Auth in @QuarkusTest; AccessTokensTest checks real tokens. */
@Mock
@Singleton
public class FakeSignInsBean implements SignIns {

    static final Map<String, UUID> PEOPLE = Map.of(
            "ana", UUID.fromString("693d3a76-9982-4253-8390-5a6834eb25bf"),
            "ben", UUID.fromString("15862493-5d94-4a7f-8735-388811d7ab67"));

    @Override
    public UUID user(String token) {
        if (token.equals("no-keys")) {
            throw new AccountsUnavailable("Could not read the keys of http://secret-host/auth/v1: refused", null);
        }
        UUID user = PEOPLE.get(token);
        if (user == null) {
            throw new InvalidToken("The sign-in has expired.");
        }
        return user;
    }
}
