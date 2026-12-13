package io.odecode.mobile;

import java.io.*;
import java.net.*;
import java.security.*;
import java.security.cert.*;
import javax.net.ssl.*;
import org.json.JSONObject;
import static java.nio.charset.StandardCharsets.UTF_8;

final class Connection {
    private final URL url;
    private final String token;
    private final SSLContext tls;

    Connection(String code) throws Exception {
        if (!code.matches("[0-9.]+:[0-9]{1,5}/[a-f0-9]{64}/[a-zA-Z0-9_-]{32}"))
            throw new IllegalArgumentException();
        String[] parts = code.split("/");
        url = new URL("https://" + parts[0] + "/");
        token = parts[2];
        tls = SSLContext.getInstance("TLS");
        tls.init(null, new TrustManager[]{new X509TrustManager() {
            public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
            public void checkClientTrusted(X509Certificate[] chain, String auth) throws CertificateException {
                throw new CertificateException();
            }
            public void checkServerTrusted(X509Certificate[] chain, String auth) throws CertificateException {
                try {
                    byte[] digest = MessageDigest.getInstance("SHA-256").digest(chain[0].getEncoded());
                    StringBuilder hex = new StringBuilder();
                    for (byte b : digest) hex.append(String.format("%02x", b & 255));
                    if (!parts[1].equals(hex.toString())) throw new CertificateException("Pair again");
                    chain[0].checkValidity();
                } catch (NoSuchAlgorithmException e) { throw new CertificateException(e); }
            }
        }}, null);
    }

    JSONObject post(JSONObject request) throws Exception {
        HttpsURLConnection http = (HttpsURLConnection) url.openConnection(Proxy.NO_PROXY);
        try {
            http.setSSLSocketFactory(tls.getSocketFactory());
            // The pairing code pins the exact leaf certificate instead of DNS identity.
            http.setHostnameVerifier((host, session) -> host.equals(url.getHost()));
            http.setInstanceFollowRedirects(false);
            http.setConnectTimeout(6000);
            http.setReadTimeout(22000);
            http.setRequestMethod("POST");
            http.setDoOutput(true);
            http.setRequestProperty("Authorization", "Bearer " + token);
            http.setRequestProperty("Content-Type", "application/json");
            byte[] data = request.toString().getBytes(UTF_8);
            http.setFixedLengthStreamingMode(data.length);
            try (OutputStream out = http.getOutputStream()) { out.write(data); }
            if (http.getResponseCode() != 200) throw new IOException("Request rejected");
            try (InputStream in = http.getInputStream()) {
                ByteArrayOutputStream buf = new ByteArrayOutputStream();
                byte[] chunk = new byte[8192];
                int n;
                while ((n = in.read(chunk)) != -1) buf.write(chunk, 0, n);
                return new JSONObject(buf.toString("UTF-8"));
            }
        } finally { http.disconnect(); }
    }
}
