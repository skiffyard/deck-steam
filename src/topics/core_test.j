# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# steam - white-box tests for the core topic.
# Spliced into steam_test.j via include - run with:
#   jennifer test src/steam_test.j

func testClientDefaults() {
    def c as Client init client("  abc  ");
    testing.assertEqual($c.key, "abc");
    testing.assertEqual($c.language, "english");
    testing.assertEqual($c.countryCode, "US");
    testing.assertEqual($c.currency, CURRENCY_USD);
    testing.assertEqual($c.timeoutMs, DEFAULT_TIMEOUT_MS);
    testing.assertEqual($c.requestTimeoutMs, DEFAULT_REQUEST_TIMEOUT_MS);
    testing.assertEqual($c.retries, DEFAULT_RETRIES);
    testing.assertEqual($c.backoffMs, DEFAULT_BACKOFF_MS);
    testing.assertTrue(hasKey($c));
}

func testKeylessClient() {
    testing.assertFalse(hasKey(client("")));
}

func testBuildersReturnCopies() {
    def c as Client init client("abc");
    def other as Client init withLanguage($c, "German");
    testing.assertEqual($other.language, "german");
    testing.assertEqual($c.language, "english");
    testing.assertEqual(withCountry($c, "de").countryCode, "DE");
    testing.assertEqual(withCurrency($c, CURRENCY_EUR).currency, CURRENCY_EUR);
    testing.assertEqual(withTimeout($c, 500).timeoutMs, 500);
    testing.assertEqual(withRequestTimeout($c, 500).requestTimeoutMs, 500);
    testing.assertEqual(withRetries($c, 0).retries, 0);
    testing.assertEqual(withBackoff($c, 3000).backoffMs, 3000);
    testing.assertTrue(isVerbose(setVerbose($c, true)));
    testing.assertFalse(isVerbose($c));
}

func testBuildersValidate() {
    testing.assertThrows("blankLanguage", "steam");
    testing.assertThrows("shortCountry", "steam");
    testing.assertThrows("zeroCurrency", "steam");
    testing.assertThrows("negativeTimeout", "steam");
    testing.assertThrows("negativeRetries", "steam");
    testing.assertThrows("negativeBackoff", "steam");
}

func blankLanguage() {
    withLanguage(client(""), "   ");
}

func shortCountry() {
    withCountry(client(""), "DEU");
}

func testWithCountryErrorNamesTheCheckedCode() {
    def threw as bool init false;
    def message as string init "";
    try {
        withCountry(client(""), "  deu  ");
    } catch (e) {
        $threw = true;
        $message = $e.message;
    }
    testing.assertTrue($threw);
    # the trimmed, uppercased form - quoting the raw input would hide the
    # padding in a terminal and read as though "deu" were three letters wide
    testing.assertContains($message, "\"DEU\"");
}

func zeroCurrency() {
    withCurrency(client(""), 0);
}

func negativeTimeout() {
    withTimeout(client(""), -1);
}

func negativeRetries() {
    withRetries(client(""), -1);
}

func negativeBackoff() {
    withBackoff(client(""), -1);
}

func testApiPath() {
    testing.assertEqual(
        apiPath("ISteamUser", "GetPlayerSummaries", 2),
        "/ISteamUser/GetPlayerSummaries/v2/");
    testing.assertEqual(
        apiPath("  ISteamNews  ", "GetNewsForApp", 2),
        "/ISteamNews/GetNewsForApp/v2/");
}

func testApiPathRejectsJunk() {
    testing.assertThrows("emptyService", "steam");
    testing.assertThrows("zeroVersion", "steam");
}

func emptyService() {
    apiPath("", "GetNewsForApp", 2);
}

func zeroVersion() {
    apiPath("ISteamNews", "GetNewsForApp", 0);
}

func testWithKeyAppendsOnlyWhenPresent() {
    def params as map of string to string init {"steamids": "1"};
    testing.assertFalse(maps.has(withKey(client(""), $params), "key"));
    testing.assertEqual(withKey(client("secret"), $params)["key"], "secret");
    testing.assertFalse(maps.has($params, "key"));
}

func testIsSecret() {
    testing.assertTrue(isSecret("key"));
    testing.assertTrue(isSecret("access_token"));
    testing.assertTrue(isSecret("token"));
    testing.assertTrue(isSecret("login_token"));
    for (def name in [
        "Key",
        "KEY",
        "webapi_key",
        "publisher_key",
        "oauth_token",
        "clientSecret",
        "Password"
    ]) {
        testing.assertTrue(isSecret($name));
    }
    testing.assertFalse(isSecret("steamids"));
}

func testRequestLine() {
    testing.assertEqual(
        requestLine("GET", "https://api.steampowered.com/x/", {"key": "secret", "a": "1"}),
        "GET https://api.steampowered.com/x/?key=<redacted>&a=1");
    testing.assertEqual(
        requestLine("GET", "https://store.example/api", {"q": "half life"}),
        "GET https://store.example/api?q=half+life");
    # a name cannot start a transcript line of its own
    testing.assertEqual(
        requestLine("GET", "https://x.example/", {"a\nsteam> b": "1", "x\nkey": "s"}),
        "GET https://x.example/?a%0Asteam%3E+b=1&x%0Akey=<redacted>");
    testing.assertEqual(
        requestLine("GET", "https://store.example/api", {}),
        "GET https://store.example/api");
}

func testStatusHint() {
    testing.assertContains(statusHint(401), "not valid");
    testing.assertContains(statusHint(429), "rate limited");
    testing.assertContains(statusHint(418), "unexpected");
}

func testEnsureOkAcceptsTwoHundreds() {
    ensureOk(200, "https://example.invalid");
    ensureOk(204, "https://example.invalid");
    testing.assertThrows("notFoundStatus", "steam");
}

func notFoundStatus() {
    ensureOk(404, "https://example.invalid");
}

# A refusal is a SteamError carrying the status; a local check carries 0.
func testARefusalIsASteamError() {
    try {
        ensureOk(429, "https://example.invalid");
        throw Error{kind: "missed", message: "ensureOk did not throw"};
    } catch (e) {
        testing.assertEqual($e.kind, "steam");
        testing.assertEqual($e.status, 429);
        testing.assertEqual(
            $e.message,
            "https://example.invalid answered HTTP 429: the key is being rate limited");
    }
    try {
        rethrown("GET https://example.invalid", "http", "malformed response");
        throw Error{kind: "missed", message: "rethrown did not throw"};
    } catch (e) {
        testing.assertEqual($e.status, 0);
        testing.assertEqual($e.message, "GET https://example.invalid failed: malformed response");
    }
    try {
        rethrown("GET https://example.invalid", "limit", "too big");
        throw Error{kind: "missed", message: "rethrown did not throw"};
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
    }
    try {
        raiseError("local");
        throw Error{kind: "missed", message: "raiseError did not throw"};
    } catch (e) {
        testing.assertEqual($e.status, 0);
    }
}

func testDecodeBodyRejectsHtml() {
    testing.assertEqual(nodeInt(decodeBody('{"n": 3}', "u"), "/n"), 3);
    testing.assertThrows("decodeHtml", "steam");
}

func decodeHtml() {
    decodeBody("<html>nope</html>", "https://example.invalid");
}

func testEnsureText() {
    testing.assertEqual(ensureText("  hi  ", "thing"), "hi");
    testing.assertThrows("blankText", "steam");
}

func blankText() {
    ensureText("   ", "thing");
}

func testEnsureAppId() {
    testing.assertEqual(ensureAppId(440), 440);
    testing.assertThrows("zeroAppId", "steam");
}

func zeroAppId() {
    ensureAppId(0);
}

func testEnsureCount() {
    testing.assertEqual(ensureCount(3, "news items"), 3);
    testing.assertThrows("zeroCount", "steam");
}

func zeroCount() {
    ensureCount(0, "news items");
}

func testRequireKey() {
    requireKey(client("abc"), "this call");
    testing.assertThrows("keylessCall", "steam");
}

func keylessCall() {
    requireKey(client(""), "this call");
}

func testJoinSteamIds() {
    testing.assertEqual(
        joinSteamIds(["76561197960287930", "[U:1:22202]"], 100),
        "76561197960287930,76561197960287930");
    testing.assertThrows("noSteamIds", "steam");
    testing.assertThrows("tooManySteamIds", "steam");
}

func noSteamIds() {
    def none as list of string init [];
    joinSteamIds($none, 100);
}

func tooManySteamIds() {
    joinSteamIds(["76561197960287930", "76561197960287931"], 1);
}

func testNodeString() {
    def v as json.Value init json.decode('{"s": "x", "i": 7, "n": null}');
    testing.assertEqual(nodeString($v, "/s"), "x");
    testing.assertEqual(nodeString($v, "/i"), "7");
    testing.assertEqual(nodeString($v, "/n"), "");
    testing.assertEqual(nodeString($v, "/missing"), "");
    testing.assertEqual(requireString($v, "/s"), "x");
}

func testNodeInt() {
    def v as json.Value init json.decode('{"i": 7, "f": 2.0, "s": "-42", "n": null}');
    testing.assertEqual(nodeInt($v, "/i"), 7);
    testing.assertEqual(nodeInt($v, "/f"), 2);
    testing.assertEqual(nodeInt($v, "/s"), -42);
    testing.assertEqual(nodeInt($v, "/n"), 0);
    testing.assertEqual(nodeInt($v, "/missing"), 0);
    testing.assertEqual(requireInt($v, "/i"), 7);
}

func testNodeFloat() {
    def v as json.Value init json.decode('{"f": 1.5, "i": 3, "s": "2.25"}');
    testing.assertEqual(nodeFloat($v, "/f"), 1.5);
    testing.assertEqual(nodeFloat($v, "/i"), 3.0);
    testing.assertEqual(nodeFloat($v, "/s"), 2.25);
    testing.assertEqual(nodeFloat($v, "/missing"), 0.0);
    testing.assertEqual(requireFloat($v, "/f"), 1.5);
}

func testNodeBool() {
    def v as json.Value init json.decode('{"t": true, "one": 1, "zero": 0, "yes": "yes", ' +
        '"no": "no"}');
    testing.assertTrue(nodeBool($v, "/t"));
    testing.assertTrue(nodeBool($v, "/one"));
    testing.assertFalse(nodeBool($v, "/zero"));
    testing.assertTrue(nodeBool($v, "/yes"));
    testing.assertFalse(nodeBool($v, "/no"));
    testing.assertFalse(nodeBool($v, "/missing"));
    testing.assertTrue(requireBool($v, "/one"));
}

func testNodeLengthAndItem() {
    def v as json.Value init json.decode('{"xs": [10, 20, 30], "n": null}');
    testing.assertEqual(nodeLength($v, "/xs"), 3);
    testing.assertEqual(nodeLength($v, "/n"), 0);
    testing.assertEqual(nodeLength($v, "/missing"), 0);
    testing.assertEqual(nodeInt(nodeItem($v, "/xs", 1), ""), 20);
}

func testNodeStringList() {
    def v as json.Value init json.decode('{"tags": ["a", "b"], "ids": [1, 2]}');
    testing.assertEqual(nodeStringList($v, "/tags"), ["a", "b"]);
    testing.assertEqual(nodeStringList($v, "/ids"), ["1", "2"]);
    def none as list of string init [];
    testing.assertEqual(nodeStringList($v, "/missing"), $none);
}

func testNodeFieldList() {
    def v as json.Value init json.decode('{"genres": [{"id": "1", "description": "Action"}, ' +
        '{"description": "Indie"}]}');
    testing.assertEqual(nodeFieldList($v, "/genres", "description"), ["Action", "Indie"]);
}

# What a reader answers for a value of the wrong shape: the message of its
# SteamError, or "read" when it returned.
func shapeProblem(reader as string, text as string, ptr as string) {
    def v as json.Value init json.decode($text);
    try {
        match ($reader) {
            when "string" { nodeString($v, $ptr); }
            when "int" { nodeInt($v, $ptr); }
            when "float" { nodeFloat($v, $ptr); }
            when "bool" { nodeBool($v, $ptr); }
            when "length" { nodeLength($v, $ptr); }
            when "strings" { nodeStringList($v, $ptr); }
            when "fields" { nodeFieldList($v, $ptr, "id"); }
            when "object" { requireObject($v, $ptr); }
            when "string!" { requireString($v, $ptr); }
            when "int!" { requireInt($v, $ptr); }
            when "float!" { requireFloat($v, $ptr); }
            when "bool!" { requireBool($v, $ptr); }
            else { throw Error{kind: "missed", message: $reader}; }
        }
    } catch (e) {
        testing.assertEqual($e.kind, "steam");
        testing.assertEqual($e.status, 0);
        testing.assertContains($e.message, "unexpected reply from Steam: ");
        return $e.message;
    }
    return "read";
}

func testReadersRefuseTheWrongType() {
    for (def bad in ["true", "1.5", "[]", '["a"]', "\{\}"]) {
        testing.assertContains(
            shapeProblem("string", '{"a": ' + $bad + '}', "/a"),
            "\"/a\" is of type");
    }
    for (def bad in [
        "true",
        "2.9",
        "1e300",
        "-1e300",
        "[7]",
        "\{\}",
        '"x"',
        '"12abc"',
        '""',
        '" 1"',
        "18446744073709551615",
        '"99999999999999999999999999999999"'
    ]) {
        testing.assertContains(shapeProblem("int", '{"a": ' + $bad + '}', "/a"), "\"/a\" ");
    }
    for (def bad in ["true", "[7]", '"x"', '"NaN"', '"1e999"']) {
        testing.assertContains(shapeProblem("float", '{"a": ' + $bad + '}', "/a"), "\"/a\" ");
    }
    for (def bad in ["2", "1.0", "[]", '"maybe"', '""']) {
        testing.assertContains(shapeProblem("bool", '{"a": ' + $bad + '}', "/a"), "is not a flag");
    }
    for (def bad in ["\{\}", '{"b": 1}', "5", '"x"', "false"]) {
        testing.assertContains(shapeProblem("length", '{"a": ' + $bad + '}', "/a"), "not a list");
    }
    testing.assertContains(
        shapeProblem("strings", '{"a": ["x", null]}', "/a"),
        "\"/a/1\" is missing");
    testing.assertContains(
        shapeProblem("fields", '{"a": [{"id": 1}, 5]}', "/a"),
        "\"/a/1\" is of type int");
    testing.assertContains(
        shapeProblem("fields", '{"a": [{"x": 1}]}', "/a"),
        "\"/a/0/id\" is missing");
}

func testRequiredValuesMustBeThere() {
    for (def reader in ["string!", "int!", "float!", "bool!"]) {
        testing.assertContains(shapeProblem($reader, "\{\}", "/a"), "\"/a\" is missing");
        testing.assertContains(shapeProblem($reader, '{"a": null}', "/a"), "\"/a\" is missing");
    }
    testing.assertContains(
        shapeProblem("object", "\{\}", "/a"),
        "\"/a\" is missing, not an object");
    testing.assertContains(
        shapeProblem("object", '{"a": 5}', "/a"),
        "\"/a\" is of type int, not an object");
}

# A field cannot be "not shared" when what should hold it is no object.
func testAbsentFieldsNeedAnObjectAroundThem() {
    for (def root in ["null", "[]", '"x"', "5"]) {
        testing.assertContains(
            shapeProblem("int", $root, "/a/b"),
            "a reply or list entry is of type");
    }
    testing.assertContains(shapeProblem("int", '{"a": 5}', "/a/b/c"), "\"/a\" is of type int");
    testing.assertContains(shapeProblem("int", '{"a": [1]}', "/a/b"), "\"/a\" is of type list");
    # the storefront's empty object
    testing.assertEqual(shapeProblem("int", '{"a": []}', "/a/b"), "read");
    testing.assertEqual(shapeProblem("int", '{"a": null}', "/a/b"), "read");
    testing.assertEqual(shapeProblem("int", "\{\}", "/a/b"), "read");
}

func testPointerKey() {
    testing.assertEqual(pointerKey("USD"), "USD");
    testing.assertEqual(pointerKey("a/b~1"), "a~1b~01");
}

func testParseHelpers() {
    testing.assertEqual(parseIntOrZero(" 12 "), 12);
    testing.assertEqual(parseIntOrZero("nope"), 0);
    testing.assertEqual(parseFloatOrZero(" 1.5 "), 1.5);
    testing.assertEqual(parseFloatOrZero("nope"), 0.0);
    testing.assertTrue(truthyWord("YES"));
    testing.assertFalse(truthyWord("off"));
    testing.assertEqual(boolToInt(true), 1);
    testing.assertEqual(boolParam(false), "0");
}

func testIsApiName() {
    testing.assertTrue(isApiName("ISteamUser"));
    testing.assertTrue(isApiName("GetSDRConfig"));
    testing.assertTrue(isApiName("HTTP2"));
    testing.assertFalse(isApiName(""));
    testing.assertFalse(isApiName("2Fast"));
    testing.assertFalse(isApiName("../../evil"));
    testing.assertFalse(isApiName("Get/News"));
    testing.assertFalse(isApiName("Get News"));
    testing.assertFalse(isApiName("Get_News"));
}

func testApiPathRefusesPathTraversal() {
    # call() takes these from the caller and splices them into the URL path
    testing.assertThrows("traversalInService", "steam");
    testing.assertThrows("traversalInMethod", "steam");
}

func traversalInService() {
    apiPath("../../ISteamNews", "GetNewsForApp", 2);
}

func traversalInMethod() {
    apiPath("ISteamNews", "GetNewsForApp/../..", 2);
}

func testHttpClientCapsTheResponseBody() {
    testing.assertTrue(MAX_RESPONSE_BYTES > 0);
    testing.assertEqual(httpClient(API_BASE, client("")).options.maxBytes, MAX_RESPONSE_BYTES);
}

func testClientFromEnv() {
    def saved as list of string init [
        os.getEnv("STEAM_API_KEY"),
        os.getEnv("STEAM_LANGUAGE"),
        os.getEnv("STEAM_COUNTRY")
    ];
    os.setEnv("STEAM_API_KEY", " envkey ");
    os.setEnv("STEAM_LANGUAGE", "German");
    os.setEnv("STEAM_COUNTRY", "de");
    def set as Client init clientFromEnv();
    os.setEnv("STEAM_LANGUAGE", "  ");
    os.setEnv("STEAM_COUNTRY", "");
    def bare as Client init clientFromEnv();
    os.setEnv("STEAM_API_KEY", $saved[0]);
    os.setEnv("STEAM_LANGUAGE", $saved[1]);
    os.setEnv("STEAM_COUNTRY", $saved[2]);
    testing.assertEqual($set.key, "envkey");
    testing.assertEqual($set.language, "german");
    testing.assertEqual($set.countryCode, "DE");
    # blank variables keep the client() defaults
    testing.assertEqual($bare.language, "english");
    testing.assertEqual($bare.countryCode, "US");
}

/**
 * A loopback base URL nothing listens on.
 *
 * @return {string} `http://127.0.0.1:port` of a listener already closed
 */
func closedBase() {
    def l as net.Listener init net.listen("127.0.0.1:0");
    def address as string init net.address($l);
    net.close($l);
    return "http://" + $address;
}

# A host that cannot be reached is the transport's net.NetError, passed on
# with its fields, for a GET and a form POST alike, and without the key.
func testTransportFailuresPassOn() {
    def base as string init closedBase();
    def r as rest.Client init httpClient($base, client("K3Y-SECRET"));
    try {
        getJson($r, "/ISteamUser/GetPlayerSummaries/v2/", {"key": "K3Y-SECRET"}, $base, 60000);
        throw Error{kind: "missed", message: "a refused GET passed"};
    } catch (e) {
        testing.assertEqual($e.kind, "net");
        def n as net.NetError init $e;
        testing.assertEqual($n.reason, "refused");
        testing.assertEqual($n.op, "connect");
        testing.assertFalse($n.sent);
        testing.assertFalse($n.replied);
        testing.assertFalse(strings.contains($n.message, "K3Y-SECRET"));
    }
    try {
        postForm(
            $r,
            "/ISteamRemoteStorage/GetPublishedFileDetails/v1/",
            "key=K3Y-SECRET",
            $base,
            60000);
        throw Error{kind: "missed", message: "a refused POST passed"};
    } catch (e) {
        testing.assertEqual($e.kind, "net");
        def n as net.NetError init $e;
        testing.assertEqual($n.reason, "refused");
        testing.assertFalse(strings.contains($n.message, "K3Y-SECRET"));
    }
}

/**
 * Serve a loopback listener with one canned answer per connection (or none,
 * to let the client wait), until the listener is closed. An answer that
 * names `charset=iso-8859-1` is sent in it.
 *
 * @param l {net.Listener} the listener
 * @param answer {string} what to write after reading the request; "" to
 *   write nothing and keep the connection open
 * @return {task of int} the server task; it returns the connections served
 */
func serveCanned(l as net.Listener, answer as string) {
    def charset as string init "utf-8";
    if (strings.contains($answer, "charset=iso-8859-1")) {
        $charset = "iso-8859-1";
    }
    return spawn {
        def served as int init 0;
        def open as list of net.Conn init [];
        while (true) {
            def conn as net.Conn;
            try {
                $conn = net.accept($l);
            } catch (e) {
                for (def held in $open) {
                    net.close($held);
                }
                return $served;
            }
            $served = $served + 1;
            net.readBytes($conn, 65536);
            if ($answer == "") {
                $open[] = $conn;
            } else {
                net.writeBytes($conn, encoding.encode($charset, $answer));
                net.close($conn);
            }
        }
        return $served;
    };
}

# A deadline keeps its generic kind.
func testTimeoutPassesOn() {
    def l as net.Listener init net.listen("127.0.0.1:0");
    def t as task of int init serveCanned($l, "");
    def c as Client init withRetries(withTimeout(client(""), 300), 0);
    try {
        getJson(httpClient("http://" + net.address($l), $c), "/x", {}, "http://x", 60000);
        throw Error{kind: "missed", message: "a silent server passed"};
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
    }
    net.close($l);
    task.wait($t);
}

# A connection closed mid-reply keeps its generic kind.
func testClosedPassesOn() {
    def c as Client init withRetries(withTimeout(client(""), 300), 0);
    def m as net.Listener init net.listen("127.0.0.1:0");
    def u as task of int init serveCanned(
        $m,
        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 500\r\n\r\n\{");
    try {
        getJson(httpClient("http://" + net.address($m), $c), "/x", {}, "http://x", 60000);
        throw Error{kind: "missed", message: "a cut reply passed"};
    } catch (e) {
        testing.assertEqual($e.kind, "closed");
    }
    net.close($m);
    task.wait($u);
}

# A JSON reply past the decoder's nesting cap is a reached cap.
func testDecodeBodyPassesTheCapOn() {
    try {
        decodeBody(
            strings.replicate("[", 1001) + strings.replicate("]", 1001),
            "https://example.invalid");
        throw Error{kind: "missed", message: "a deep reply passed"};
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
    }
}

/**
 * GET and POST a server with one canned answer.
 *
 * @param answer {string} the answer
 * @return {list of SteamError} what the GET and the POST threw
 */
func refusalsOf(answer as string) {
    def out as list of SteamError init [];
    def c as Client init withRetries(client(""), 0);
    def l as net.Listener init net.listen("127.0.0.1:0");
    def t as task of int init serveCanned($l, $answer);
    def r as rest.Client init httpClient("http://" + net.address($l), $c);
    try {
        getJson($r, "/x", {"q": "1"}, "http://x", 60000);
    } catch (e) {
        $out[] = $e;
    }
    try {
        ensureOk(postForm($r, "/x", "q=1", "http://x", 60000).status, "http://x");
    } catch (e) {
        $out[] = $e;
    }
    net.close($l);
    task.wait($t);
    return $out;
}

# A refusal keeps its status whatever the encoding of its body.
func testRefusalsThatAreNotUtf8KeepTheirStatus() {
    def head as string init "HTTP/1.1 429 Too Many Requests\r\n" +
        "Content-Type: text/html; charset=iso-8859-1\r\nConnection: close\r\n\r\n";
    def got as list of SteamError init refusalsOf($head + "überlastet");
    testing.assertEqual(len($got), 2);
    for (def e in $got) {
        testing.assertEqual($e.kind, "steam");
        testing.assertEqual($e.status, 429);
        testing.assertContains($e.message, "HTTP 429: the key is being rate limited");
    }
    $got = refusalsOf($head + "slow down");
    testing.assertEqual($got[0].message, "GET http://x failed: HTTP 429: slow down");
    $got = refusalsOf(strings.replace($head, "429 Too Many Requests", "200 OK") + "ü");
    testing.assertEqual($got[0].status, 0);
    testing.assertContains($got[0].message, "not UTF-8");
}

# Numbers outside int64 keep their digits as text and read as the nearest
# float; an int cannot hold them.
func testIntegersOutsideInt64() {
    def v as json.Value init json.decode('{"n": 18446744073709551615}');
    testing.assertEqual(nodeString($v, "/n"), "18446744073709551615");
    testing.assertEqual(nodeFloat($v, "/n"), 18446744073709551615.0);
}

func testCountryIsTwoLetters() {
    for (def bad in ["12", "D1", "ÄÖ", "D-"]) {
        try {
            withCountry(client(""), $bad);
            throw Error{kind: "missed", message: $bad};
        } catch (e) {
            testing.assertEqual($e.kind, "steam");
        }
    }
}

# The body in a refusal's message is one cleaned line of at most 200
# characters.
func testRefusedGetQuotesAShortExcerpt() {
    def head as string init "HTTP/1.1 403 Forbidden\r\nContent-Type: text/html; charset=utf-8\r\n" +
        "Connection: close\r\n\r\n";
    def got as list of SteamError init refusalsOf($head + "<h1>No\r\n\taccess" +
        convert.fromCodepoint(27) + "[31m</h1>" + convert.fromCodepoint(8238));
    testing.assertEqual($got[0].status, 403);
    testing.assertEqual($got[0].message, "GET http://x failed: HTTP 403: <h1>No access?[31m</h1>?");
    $got = refusalsOf($head + strings.replicate("ä", 5000));
    testing.assertEqual(
        $got[0].message,
        "GET http://x failed: HTTP 403: " + strings.replicate("ä", 200) + "...");
}

/**
 * Read one HTTP request, headers and body.
 *
 * @param conn {net.Conn} the connection
 * @return {string} the request as text
 */
func readRequest(conn as net.Conn) {
    def text as string init "";
    while (true) { # lint-disable: L105
        $text = $text + encoding.decode("utf-8", net.readBytes($conn, 65536));
        def head as int init strings.indexOf($text, "\r\n\r\n");
        if ($head < 0) {
            continue;
        }
        def body as int init 0;
        for (def line in strings.split($text[..$head], "\r\n")) {
            if (strings.startsWith(strings.lower($line), "content-length:")) {
                $body = convert.toInt(strings.trim($line[15..]));
            }
        }
        if (len($text) >= $head + 4 + $body) {
            return $text;
        }
    }
}

/**
 * Serve one canned answer per connection, in order.
 *
 * @param l {net.Listener} the listener; close it when the answers are spent
 * @param answers {list of string} the raw answers
 * @return {task of list of string} the requests received, as text
 */
func serveEach(l as net.Listener, answers as list of string) {
    return spawn {
        def got as list of string init [];
        for (def answer in $answers) {
            def conn as net.Conn;
            try {
                $conn = net.accept($l);
            } catch (e) {
                return $got;
            }
            $got[] = readRequest($conn);
            net.writeBytes($conn, encoding.encode("utf-8", $answer));
            net.close($conn);
        }
        return $got;
    };
}

/**
 * A raw 200 answer with a JSON body.
 *
 * @param body {string} the JSON text
 * @return {string} the answer
 */
func okAnswer(body as string) {
    return "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n" + $body;
}

# The deadline covers the whole call: a reply that trickles inside the idle
# timeout, and the waits between retries.
func testRequestTimeoutBoundsATricklingReply() {
    def l as net.Listener init net.listen("127.0.0.1:0");
    def t as task of null init spawn {
        def conn as net.Conn init net.accept($l);
        try {
            readRequest($conn);
            net.writeBytes(
                $conn,
                encoding.encode("utf-8", "HTTP/1.1 200 OK\r\nContent-Length: 50\r\n\r\n"));
            for (def i in 0..50) {
                net.writeBytes($conn, encoding.encode("utf-8", " "));
                time.sleep(time.fromMilliseconds(100));
            }
        } catch (e) {
            # the client went away
            net.close($conn);
            return;
        }
        net.close($conn);
    };
    def c as Client init withRequestTimeout(withTimeout(client("K3Y"), 2000), 400);
    def began as time.Time init time.now();
    try {
        apiGetAt("http://" + net.address($l), $c, "ISteamUser", "GetFriendList", 1, {});
        throw Error{kind: "missed", message: "a trickling reply passed"};
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
        testing.assertContains(
            $e.message,
            "/ISteamUser/GetFriendList/v1/ failed: no complete reply within 400 ms");
        testing.assertFalse(strings.contains($e.message, "K3Y"));
    }
    testing.assertTrue(time.milliseconds(time.sub(time.now(), $began)) < 3000);
    net.close($l);
    task.wait($t);
}

func testRequestTimeoutBoundsTheRetries() {
    def l as net.Listener init net.listen("127.0.0.1:0");
    def t as task of int init serveCanned(
        $l,
        "HTTP/1.1 503 Busy\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
    def c as Client init withRequestTimeout(withBackoff(client(""), 5000), 400);
    try {
        apiPostAt(
            "http://" + net.address($l),
            $c,
            "ISteamRemoteStorage",
            "GetPublishedFileDetails",
            1,
            {});
        throw Error{kind: "missed", message: "an endless retry passed"};
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
    }
    net.close($l);
    task.wait($t);
}

func testRequestTimeoutRange() {
    testing.assertEqual(
        callDeadline(withRequestTimeout(client(""), 0)),
        DEFAULT_REQUEST_TIMEOUT_MS);
    testing.assertEqual(callDeadline(withRequestTimeout(client(""), 9223372036854)), 9223372036854);
    for (def bad in [-1, 9223372036855]) {
        try {
            withRequestTimeout(client(""), $bad);
            throw Error{kind: "missed", message: convert.toString($bad)};
        } catch (e) {
            testing.assertEqual($e.kind, "steam");
        }
        # a hand-built client is refused before anything is sent
        def c as Client init client("");
        $c.requestTimeoutMs = $bad;
        try {
            apiGetAt(closedBase(), $c, "ISteamNews", "GetNewsForApp", 2, {});
            throw Error{kind: "missed", message: convert.toString($bad)};
        } catch (e) {
            testing.assertEqual($e.kind, "steam");
            testing.assertContains($e.message, "request timeout");
        }
    }
}

# A cancelled caller stops the request and stays kind "cancelled".
func testCancellationPassesOn() {
    def l as net.Listener init net.listen("127.0.0.1:0");
    def server as task of int init serveCanned($l, "");
    def base as string init "http://" + net.address($l);
    def call as task of json.Value init spawn {
        return apiGetAt($base, client(""), "ISteamNews", "GetNewsForApp", 2, {});
    };
    time.sleep(time.fromMilliseconds(200));
    task.cancel($call);
    try {
        task.wait($call);
        throw Error{kind: "missed", message: "a cancelled call returned"};
    } catch (e) {
        testing.assertEqual($e.kind, "cancelled");
    }
    net.close($l);
    task.wait($server);
}

# A redirect from the Web API is an answer like any other refusal: nothing is
# sent to the host it names.
func testApiRedirectsAreNotFollowed() {
    testing.assertEqual(httpClient(STORE_BASE, client("")).options.maxRedirects, 3);
    for (def status in ["302 Found", "307 Temporary Redirect", "308 Permanent Redirect"]) {
        def l as net.Listener init net.listen("127.0.0.1:0");
        def base as string init "http://" + net.address($l);
        def answer as string init "HTTP/1.1 " + $status + "\r\nLocation: " +
            strings.replace($base, "127.0.0.1", "localhost") + "/other\r\nContent-Length: 0\r\n" +
            "Connection: close\r\n\r\n";
        def t as task of int init serveCanned($l, $answer);
        for (def verb in ["GET", "POST"]) {
            try {
                if ($verb == "GET") {
                    apiGetAt($base, client("K3Y"), "ISteamUser", "GetFriendList", 1, {});
                } else {
                    apiPostAt(
                        $base,
                        client("K3Y"),
                        "ISteamRemoteStorage",
                        "GetPublishedFileDetails",
                        1,
                        {"a": "1"});
                }
                throw Error{kind: "missed", message: $status};
            } catch (e) {
                testing.assertEqual($e.kind, "steam");
                testing.assertEqual($e.status, convert.toInt($status[..3]));
            }
        }
        net.close($l);
        testing.assertEqual(task.wait($t), 2);
    }
}

# The form POST lookups are keyless: the client's key stays out of the body.
func testApiPostSendsNoKey() {
    def l as net.Listener init net.listen("127.0.0.1:0");
    def t as task of list of string init serveEach($l, [okAnswer('{"ok": 1}')]);
    apiPostAt(
        "http://" + net.address($l),
        client("K3Y-SECRET"),
        "ISteamRemoteStorage",
        "GetPublishedFileDetails",
        1,
        {"itemcount": "1"});
    def got as list of string init task.wait($t);
    net.close($l);
    testing.assertContains($got[0], "itemcount=1");
    testing.assertFalse(strings.contains($got[0], "K3Y-SECRET"));
}

# `call` checks its names and version before it sends anything.
func testCallRefusesABadMethod() {
    testing.assertThrows("callBadInterface", "steam");
    testing.assertThrows("callBadMethod", "steam");
    testing.assertThrows("callZeroVersion", "steam");
}

func callBadInterface() {
    call(client(""), "../x", "GetAppList", 2, {});
}

func callBadMethod() {
    call(client(""), "ISteamApps", "Get/AppList", 2, {});
}

func callZeroVersion() {
    call(client(""), "ISteamApps", "GetAppList", 0, {});
}
