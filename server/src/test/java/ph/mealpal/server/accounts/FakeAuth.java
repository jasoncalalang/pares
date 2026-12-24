package ph.mealpal.server.accounts;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Consumer;
import org.jose4j.jwk.EcJwkGenerator;
import org.jose4j.jwk.EllipticCurveJsonWebKey;
import org.jose4j.jwk.JsonWebKeySet;
import org.jose4j.jws.AlgorithmIdentifiers;
import org.jose4j.jws.JsonWebSignature;
import org.jose4j.jwt.JwtClaims;
import org.jose4j.keys.EllipticCurves;
import org.jose4j.lang.JoseException;

/** Stands in for Supabase Auth: it publishes its keys and signs access tokens shaped like the real ones. */
public final class FakeAuth implements AutoCloseable {

    public final AtomicInteger keyRequests = new AtomicInteger();

    private final HttpServer http;
    private EllipticCurveJsonWebKey key = newKey("key-1");
    private volatile boolean down;

    public FakeAuth() {
        try {
            http = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
        http.createContext("/auth/v1/.well-known/jwks.json", exchange -> {
            keyRequests.incrementAndGet();
            byte[] body = new JsonWebKeySet(key).toJson().getBytes(StandardCharsets.UTF_8);
            exchange.sendResponseHeaders(down ? 500 : 200, body.length);
            exchange.getResponseBody().write(body);
            exchange.close();
        });
        http.start();
    }

    public String issuer() {
        return "http://127.0.0.1:" + http.getAddress().getPort() + "/auth/v1";
    }

    public void goDown() {
        down = true;
    }

    /** Signs with a new key from here on, as a rotation does. */
    public void rotateTo(String kid) {
        key = newKey(kid);
    }

    public String token(UUID user) {
        return token(user, claims -> {});
    }

    /** A good token for [user] with [change] made to its claims. */
    public String token(UUID user, Consumer<JwtClaims> change) {
        return sign(claims(user, change), key, AlgorithmIdentifiers.ECDSA_USING_P256_CURVE_AND_SHA256);
    }

    public JwtClaims claims(UUID user, Consumer<JwtClaims> change) {
        JwtClaims claims = new JwtClaims();
        claims.setIssuer(issuer());
        claims.setSubject(user.toString());
        claims.setAudience("authenticated");
        claims.setIssuedAtToNow();
        claims.setExpirationTimeMinutesInTheFuture(60);
        claims.setClaim("role", "authenticated");
        claims.setClaim("email", "ana@example.com");
        change.accept(claims);
        return claims;
    }

    public EllipticCurveJsonWebKey key() {
        return key;
    }

    static String sign(JwtClaims claims, EllipticCurveJsonWebKey key, String algorithm) {
        return sign(claims, key.getKeyId(), key.getPrivateKey(), algorithm);
    }

    static String sign(JwtClaims claims, String kid, java.security.Key signingKey, String algorithm) {
        JsonWebSignature jws = new JsonWebSignature();
        jws.setPayload(claims.toJson());
        jws.setKeyIdHeaderValue(kid);
        jws.setAlgorithmHeaderValue(algorithm);
        jws.setKey(signingKey);
        jws.setDoKeyValidation(false);
        jws.setAlgorithmConstraints(org.jose4j.jwa.AlgorithmConstraints.NO_CONSTRAINTS);
        try {
            return jws.getCompactSerialization();
        } catch (JoseException e) {
            throw new IllegalStateException(e);
        }
    }

    static EllipticCurveJsonWebKey newKey(String kid) {
        try {
            EllipticCurveJsonWebKey key = EcJwkGenerator.generateJwk(EllipticCurves.P256);
            key.setKeyId(kid);
            return key;
        } catch (JoseException e) {
            throw new IllegalStateException(e);
        }
    }

    @Override
    public void close() {
        http.stop(0);
    }
}
