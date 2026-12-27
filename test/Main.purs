module Test.Main where

import Prelude

import Data.Either (Either(..))
import Data.Foldable (foldMap, for_)
import Data.Maybe (Maybe(..), fromMaybe)
import Data.String as String
import Effect (Effect)
import Effect.Aff (launchAff_, makeAff, nonCanceler)
import Effect.Class (liftEffect)
import Effect.Console (log, logShow)
import Effect.Ref as Ref
import Effect.Uncurried (EffectFn2, runEffectFn2)
import Foreign.Object (lookup)
import Node.Buffer as Buffer
import Node.Encoding (Encoding(..))
import Node.EventEmitter (on_, once, once_)
import Node.HTTP as HTTP
import Node.HTTP.ClientRequest as Client
import Node.HTTP.IncomingMessage as IM
import Node.HTTP.OutgoingMessage as OM
import Node.HTTP.Server (closeAllConnections)
import Node.HTTP.Server as Server
import Node.HTTP.ServerResponse as ServerResponse
import Node.HTTP.Types (HttpServer', IMServer, IncomingMessage, ServerResponse)
import Node.HTTPS as HTTPS
import Node.Net.Server (listenTcp)
import Node.Net.Server as NetServer
import Node.Net.Socket as Socket
import Node.Stream (Writable, end, pipe)
import Node.Stream as Stream
import Partial.Unsafe (unsafeCrashWith)
import Test.Assert (assertEqual)
import Unsafe.Coerce (unsafeCoerce)

foreign import setTimeoutImpl :: EffectFn2 Int (Effect Unit) Unit

foreign import stdout :: forall r. Writable r

main :: Effect Unit
main = do
  testBasic
  testUpgrade
  testCookies
  testHttpsServer
  testHttps
  testLargeContentLengthPost
  testLargePipeEchoPost
  testSlowSenderPipeEchoPost
  testChunkedPostAndKeepAlive

killServer :: forall transmissionType. HttpServer' transmissionType -> Effect Unit
killServer s = do
  let ns = Server.toNetServer s
  closeAllConnections s
  NetServer.close ns

respond :: Effect Unit -> IncomingMessage IMServer -> ServerResponse -> Effect Unit
respond closeServer req res = do
  ServerResponse.setStatusCode 200 res
  let
    inputStream = IM.toReadable req
    om = ServerResponse.toOutgoingMessage res
    outputStream = OM.toWriteable om

  log (IM.method req <> " " <> IM.url req)
  case IM.method req of
    "GET" -> do
      let
        html = foldMap (_ <> "\n")
          [ "<form method='POST' action='/'>"
          , "  <input name='text' type='text'>"
          , "  <input type='submit'>"
          , "</form>"
          ]

      OM.setHeader "Content-Type" "text/html" om
      void $ Stream.writeString outputStream UTF8 html
      Stream.end outputStream
    "POST" ->
      pipe inputStream outputStream
    _ ->
      unsafeCrashWith "Unexpected HTTP method"
  closeServer

testBasic :: Effect Unit
testBasic = do
  server <- HTTP.createServer
  server # once_ Server.requestH (respond (killServer server))
  let netServer = Server.toNetServer server
  netServer # once_ NetServer.listeningH do
    log "Listening on port 8080."
    let uri = "http://localhost:8080"
    log ("GET " <> uri <> ":")
    req <- HTTP.get uri
    req # once_ Client.responseH logResponse
    end (OM.toWriteable $ Client.toOutgoingMessage req)
  listenTcp netServer { host: "localhost", port: 8080 }

mockCert :: String
mockCert =
  """-----BEGIN CERTIFICATE-----
MIIDWDCCAkCgAwIBAgIJAKm4yWuzx7UpMA0GCSqGSIb3DQEBCwUAMEExCzAJBgNV
BAYTAlVTMRMwEQYDVQQIDApDYWxpZm9ybmlhMR0wGwYDVQQKDBRwdXJlc2NyaXB0
LW5vZGUtaHR0cDAeFw0xNzA3MjMwMTM4MThaFw0xNzA4MjIwMTM4MThaMEExCzAJ
BgNVBAYTAlVTMRMwEQYDVQQIDApDYWxpZm9ybmlhMR0wGwYDVQQKDBRwdXJlc2Ny
aXB0LW5vZGUtaHR0cDCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAMrI
7YGwOVZJGemgeGm8e6MTydSQozxlHYwshHDb83pB2LUhkguSRHoUe9CO+uDGemKP
BHMHFCS1Nuhgal3mnCPNbY/57mA8LDIpjJ/j9UD85Aw5c89yEd8MuLoM1T0q/APa
LOmKMgzvfpA0S1/6Hr5Ef/tGdE1gFluVirhgUqvbIBJzqTraQq89jwf+4YmzjCO7
/6FIY0pn4xgcSGyd3i2r/DGbL42QlNmq2MarxxdFJo1llK6YIBhS/fAJCp6hsAnX
+m4hClvJ17Rt+46q4C7KCP6J1U5jFIMtDF7jw6uBr/macenF/ApAHUW0dAiBP9qG
fI2l64syxNSUS3of9p0CAwEAAaNTMFEwHQYDVR0OBBYEFPlsFrLCVM6zgXzKMkDN
lzkLLoCfMB8GA1UdIwQYMBaAFPlsFrLCVM6zgXzKMkDNlzkLLoCfMA8GA1UdEwEB
/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAKvNsmnuO65CUnU1U85UlXYSpyA2
f1SVCwKsRB9omFCbtJv8nZOrFSfooxdNJ0LiS7t4cs6v1+441+Sg4aLA14qy4ezv
Fmjt/0qfS3GNjJRr9KU9ZdZ3oxu7qf2ILUneSJOuU/OjP42rZUV6ruyauZB79PvB
25ENUhpA9z90REYjHuZzUeI60/aRwqQgCCwu5XYeIIxkD+WBPh2lxCfASwQ6/1Iq
fEkZtgzKvcprF8csbb2RNu2AVF2jdxChtl/FCUlSSX13VCROf6dOYJPid9s/wKpE
nN+b2NNE8OJeuskvEckzDe/hbkVptUNi4q2G8tBoKjPPTjdiLjtxuNz7OT0=
-----END CERTIFICATE-----"""

mockKey :: String
mockKey =
  """-----BEGIN PRIVATE KEY-----
MIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQDKyO2BsDlWSRnp
oHhpvHujE8nUkKM8ZR2MLIRw2/N6Qdi1IZILkkR6FHvQjvrgxnpijwRzBxQktTbo
YGpd5pwjzW2P+e5gPCwyKYyf4/VA/OQMOXPPchHfDLi6DNU9KvwD2izpijIM736Q
NEtf+h6+RH/7RnRNYBZblYq4YFKr2yASc6k62kKvPY8H/uGJs4wju/+hSGNKZ+MY
HEhsnd4tq/wxmy+NkJTZqtjGq8cXRSaNZZSumCAYUv3wCQqeobAJ1/puIQpbyde0
bfuOquAuygj+idVOYxSDLQxe48Orga/5mnHpxfwKQB1FtHQIgT/ahnyNpeuLMsTU
lEt6H/adAgMBAAECggEBALSe/54SXx/SAPitbFOSBPYefBmPszXqQsVGKbl00IvG
9sVvX2xbHg83C4masS9g2kXLaYUjevevSXb12ghFjjH9mmcxkPe64QrVI2KPYzY9
isqwqczOp8hqxmdBYvYWwV6VCIgEBcyrzamYSsL0QEntLamc+Z6pxYBR1LuhYEGd
Vq0A+YL/4CZi320+pt05u/635Daon33JqhvDa0QK5xvFYKEcB+IY5eqByOx7nJl8
A55oVagBVjpi//rwoge5aCfbcdyHUmBFYkuCI6SJhvwDmfSHWDkyWWsZAJY5sosN
a824N7XX5ZiBYir+E4ldC6ZlFOnQK5f6Fr0MJeM8uikCgYEA+HAgYgKBpezCrJ0B
I/inIfynaW8k3SCSQhYvqPK591cBKXwghCG2vpUwqIVO/ROP070L9/EtNrFs5fPv
xHQA8P3Weeail6gl9UR5oKNU3bcbIFunUtWi1ua86g/aaofub/hBq2xR+HSnV91W
Ycwewyfc/0j94kDOAFgSGOz0BscCgYEA0PUQXtuu05YTmz2TDtknCcQOVm/UnEg6
1FsKPzmoxWsAMtHXf3FbD3vHql1JfPTJPNcxEEL6fhA1l7ntailHltx8dt9bXmYJ
ANM0n8uSKde5MoFbMhmyYTcRxJW9EC2ivqLotd5iL1mbfvdF02cWmr/5KNxUO1Hk
7TkJturwo3sCgYBc/gNxDEUhKX05BU/O+hz9QMgdVAf1aWK1r/5I/AoWBhAeSiMV
slToA4oCGlwVqMPWWtXnCfSFm2YKsQNXgqBzlGA6otTLdZo3s1jfgyOaFhbmRshb
3jGkxRuDdUmpRJZAfSl/k/0exfN5lRTnaHM/U2WKfPTjQqSZRl4HzHIPMwKBgFVE
W0zKClou+Is1oifB9wsmJM+izLiFRPRYviK0raj5k9gpBu3rXMRBt2VOsek6nk+k
ZFIFcuA0Txo99aKHe74U9PkxBcDMlEnw5Z17XYaTj/ALFyKnl8HRzf9RNxg99xYh
tiJYv+ogf7JcxvKQM4osYkkJN5oJPgiLaOpqjo23AoGBAN3g5kvsYj3OKGh89pGk
osLeL+NNUBDvFsrvFzPMwPGDup6AB1qX1pc4RfyQGzDJqUSTpioWI5v1O6Pmoiak
FO0u08Tb/091Bir5kgglUSi7VnFD3v8ffeKpkkJvtYUj7S9yoH9NQPVhKVCq6mna
TbGfXbnVfNmqgQh71+k02p6S
-----END PRIVATE KEY-----"""

testHttpsServer :: Effect Unit
testHttpsServer = do
  mockKey' <- Buffer.fromString mockKey UTF8
  mockCert' <- Buffer.fromString mockCert UTF8
  server <- HTTPS.createSecureServer'
    { key: [ mockKey' ]
    , cert: [ mockCert' ]
    }
  server # once_ Server.requestH \_ res -> do
    ServerResponse.setStatusCode 200 res
    let
      om = ServerResponse.toOutgoingMessage res
      outputStream = OM.toWriteable om
    OM.setHeader "Content-Type" "text/plain" om
    void $ Stream.writeString outputStream UTF8 "secure-hello"
    Stream.end outputStream
  let netServer = Server.toNetServer server
  netServer # once_ NetServer.listeningH do
    log "Secure server listening on port 8081."
    let
      optsR =
        { protocol: "https:"
        , method: "GET"
        , hostname: "localhost"
        , port: 8081
        , path: "/"
        , rejectUnauthorized: false
        }
    log $ optsR.method <> " " <> optsR.protocol <> "//" <> optsR.hostname <> ":" <> show optsR.port <> optsR.path <> ":"
    req <- HTTPS.requestOpts optsR
    req # once_ Client.responseH \response -> do
      assertEqual { expected: 200, actual: IM.statusCode response }
      log "testHttpsServer - secure response received."
      logResponse response
      killServer server
    end (OM.toWriteable $ Client.toOutgoingMessage req)
  listenTcp netServer { host: "localhost", port: 8081 }

testHttps :: Effect Unit
testHttps = do
  mockKey' <- Buffer.fromString mockKey UTF8
  mockCert' <- Buffer.fromString mockCert UTF8
  server <- HTTPS.createSecureServer'
    { key: [ mockKey' ]
    , cert: [ mockCert' ]
    }
  server # once_ Server.requestH \req res -> do
    ServerResponse.setStatusCode 200 res
    let
      om = ServerResponse.toOutgoingMessage res
      outputStream = OM.toWriteable om
    OM.setHeader "Content-Type" "text/plain" om
    void $ Stream.writeString outputStream UTF8 ("secure:" <> IM.url req)
    Stream.end outputStream
  let netServer = Server.toNetServer server
  netServer # once_ NetServer.listeningH do
    log "Secure server listening on port 8083."
    let uri = "https://localhost:8083/badge"
    log ("GET " <> uri <> ":")
    req <- HTTPS.request' uri { rejectUnauthorized: false }
    req # once_ Client.responseH \response -> do
      assertEqual { expected: 200, actual: IM.statusCode response }
      log "testHttps - secure URL request received."
      logResponse response
      killServer server
    end (OM.toWriteable $ Client.toOutgoingMessage req)
  listenTcp netServer { host: "localhost", port: 8083 }

testCookies :: Effect Unit
testCookies = do
  server <- HTTP.createServer
  server # once_ Server.requestH \_ res -> do
    ServerResponse.setStatusCode 200 res
    let om = ServerResponse.toOutgoingMessage res
        outputStream = OM.toWriteable om
    OM.setHeader "Set-Cookie" "cookie1=firstcookie" om
    void $ Stream.writeString outputStream UTF8 "ok"
    Stream.end outputStream
  let netServer = Server.toNetServer server
  netServer # once_ NetServer.listeningH do
    log "Cookies server listening on port 8082."
    req <- HTTP.get "http://localhost:8082/"
    req # once_ Client.responseH \response -> do
      assertEqual { expected: Just [ "cookie1=firstcookie" ], actual: IM.cookies response }
      log "testCookies - cookie parsed."
      killServer server
    end (OM.toWriteable $ Client.toOutgoingMessage req)
  listenTcp netServer { host: "localhost", port: 8082 }

logResponse :: forall imTy. IncomingMessage imTy -> Effect Unit
logResponse response = void do
  log "Headers:"
  logShow $ IM.headers response
  log "Cookies:"
  logShow $ IM.cookies response
  log "Response:"
  pipe (IM.toReadable response) stdout

testUpgrade :: Effect Unit
testUpgrade = launchAff_ do
  server <- liftEffect HTTP.createServer
  let netServer = Server.toNetServer server
  waitUntilListening netServer

  -- This tests that the upgrade callback is not called when the request is not an HTTP upgrade
  doRegularRequest server

  -- These two requests test that the upgrade callback is called and that it has
  -- access to the original request and can write to the underlying TCP socket
  checkUpgradeRequest server
  checkWebSocketUpgrade server

  liftEffect do
    closeAllConnections server
    NetServer.close netServer
  where
  httpPort = 3000

  waitUntilListening netServer = makeAff \done -> do
    netServer # once_ NetServer.listeningH do
      liftEffect $ log $ "Listening on port " <> show httpPort <> "."
      done $ Right unit
    listenTcp netServer { host: "localhost", port: httpPort }
    pure nonCanceler

  doRegularRequest server = makeAff \done -> do
    rmListener <- server # once Server.upgradeH \_ _ _ -> do
      unsafeCrashWith "testUpgrade - regularRequest - got an upgrade request when expected simple request"
    server # once_ Server.requestH (respond mempty)

    reqSimple <- HTTP.requestOpts { port: httpPort }
    reqSimple # once_ Client.responseH \response -> do
      if (IM.statusCode response /= 200) then
        unsafeCrashWith $ "testUpgrade - regularRequest - unexpected response to simple request: " <> show (IM.statusCode response)
      else do
        rmListener
        log "testUpgrade - regularRequest - Got regular response."
        done $ Right unit
    end (OM.toWriteable $ Client.toOutgoingMessage reqSimple)
    pure nonCanceler

  checkUpgradeRequest server = makeAff \done -> do
    rmListener <- server # once Server.requestH \_ -> do
      unsafeCrashWith "testUpgrade - checkUpgradeRequest - request handler fired instead of upgrade handler"
    server # once_ Server.upgradeH \req socket _ -> do
      case fromMaybe "" $ lookup "upgrade" $ IM.headers req of
        "websocket" ->
          unsafeCrashWith "testUpgrade - checkUpgradeRequest - expected non-websocket upgrade but got websocket upgrade"
        _ -> do
          void $ Stream.writeString (Socket.toDuplex socket) UTF8
            "HTTP/1.1 426 Upgrade Required\r\nContent-Length: 0\r\n\r\n"
          void $ Stream.end (Socket.toDuplex socket)

    reqUpgrade <- HTTP.requestOpts
      { port: httpPort
      , headers: unsafeCoerce
          { "Connection": "upgrade"
          , "Upgrade": "something"
          }
      }
    reqUpgrade # once_ Client.responseH \response -> do
      if (IM.statusCode response /= 426) then
        unsafeCrashWith $ "Unexpected response to upgrade request on `testUpgrade`: " <> show (IM.statusCode response)
      else do
        rmListener
        log "testUpgrade - checkUpgradeRequest - Got upgrade required response."
        done $ Right unit
    end (OM.toWriteable $ Client.toOutgoingMessage reqUpgrade)
    pure nonCanceler

  checkWebSocketUpgrade server = makeAff \done -> do
    rmListener <- server # once Server.requestH \_ -> do
      unsafeCrashWith "testUpgrade - checkWebSocketUpgrade - request handler fired instead of upgrade handler"
    server # once_ Server.upgradeH \req socket _ -> do
      case fromMaybe "" $ lookup "upgrade" $ IM.headers req of
        "websocket" -> do
          void $ Stream.writeString (Socket.toDuplex socket) UTF8
            "HTTP/1.1 101 Switching Protocols\r\nContent-Length: 0\r\n\r\n"
          void $ Stream.end (Socket.toDuplex socket)
        _ ->
          unsafeCrashWith "testUpgrade - checkWebSocketUpgrade - expected websocket upgrade but got non-websocket upgrade"

    reqWSUpgrade <- HTTP.requestOpts
      { port: httpPort
      , headers: unsafeCoerce
          { "Connection": "upgrade"
          , "Upgrade": "websocket"
          }
      }
    reqWSUpgrade # once_ Client.responseH \response -> do
      if (IM.statusCode response /= 101) then
        unsafeCrashWith "Unexpected response to websocket upgrade request on `testUpgrade`"
      else do
        rmListener
        mbSocket <- IM.socket response
        for_ mbSocket \socket -> do
          log "Destroying socket"
          Stream.destroy (Socket.toDuplex socket)
        log "testUpgrade - checkWebSocketUpgrade - Successfully upgraded to websocket."
        done $ Right unit

    end (OM.toWriteable $ Client.toOutgoingMessage reqWSUpgrade)
    pure nonCanceler

repeatStr :: Int -> String -> String
repeatStr n s = go n ""
  where
  go k acc
    | k <= 0 = acc
    | otherwise = go (k - 1) (acc <> s)

-- | Verifies multi-packet Content-Length request body streaming (>200 KB) and
-- | clean request stream completion (`endH`) on the server.
testLargeContentLengthPost :: Effect Unit
testLargeContentLengthPost = do
  let payload = repeatStr 2048 "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  let expectedLen = String.length payload
  server <- HTTP.createServer
  server # once_ Server.requestH \req res -> do
    totalRef <- Ref.new 0
    let readable = IM.toReadable req
    readable # on_ Stream.dataH \buf -> do
      sz <- Buffer.size buf
      Ref.modify_ (_ + sz) totalRef
    readable # once_ Stream.endH do
      got <- Ref.read totalRef
      ServerResponse.setStatusCode 200 res
      let om = ServerResponse.toOutgoingMessage res
          out = OM.toWriteable om
          reply = "len=" <> show got
      OM.setHeader "Content-Type" "text/plain" om
      OM.setHeader "Content-Length" (show (String.length reply)) om
      void $ Stream.writeString out UTF8 reply
      Stream.end out
  let netServer = Server.toNetServer server
  netServer # once_ NetServer.listeningH do
    let opts =
          { method: "POST"
          , hostname: "localhost"
          , port: 8084
          , path: "/upload"
          , headers: unsafeCoerce { "Content-Length": show expectedLen }
          }
    req <- HTTP.requestOpts opts
    req # once_ Client.responseH \response -> do
      assertEqual { expected: 200, actual: IM.statusCode response }
      bodyRef <- Ref.new ""
      let r = IM.toReadable response
      r # on_ Stream.dataH \buf -> do
        s <- Buffer.toString UTF8 buf
        Ref.modify_ (_ <> s) bodyRef
      r # once_ Stream.endH do
        body <- Ref.read bodyRef
        assertEqual { expected: "len=" <> show expectedLen, actual: body }
        log ("testLargeContentLengthPost - received " <> body)
        killServer server
    let w = OM.toWriteable (Client.toOutgoingMessage req)
    void $ Stream.writeString w UTF8 payload
    Stream.end w
  listenTcp netServer { host: "localhost", port: 8084 }

-- | Verifies multi-megabyte HTTP POST echoed directly via `Stream.pipe`:
-- | ensures flowing chunks are forwarded once in strict FIFO order without
-- | replaying a duplicated prefix when the deferred pipe drain fires.
testLargePipeEchoPost :: Effect Unit
testLargePipeEchoPost = do
  let block = repeatStr 64 "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  -- 2 MiB payload with distinct head/tail markers so any prefix duplication fails immediately.
  let payload = "HEAD_MARKER:" <> repeatStr 512 block <> ":TAIL_MARKER"
  let expectedLen = String.length payload
  server <- HTTP.createServer
  server # once_ Server.requestH \req res -> do
    ServerResponse.setStatusCode 200 res
    let om = ServerResponse.toOutgoingMessage res
    OM.setHeader "Content-Type" "application/octet-stream" om
    void $ pipe (IM.toReadable req) (OM.toWriteable om)
  let netServer = Server.toNetServer server
  netServer # once_ NetServer.listeningH do
    let opts =
          { method: "POST"
          , hostname: "localhost"
          , port: 8086
          , path: "/pipe-echo"
          , headers: unsafeCoerce { "Content-Length": show expectedLen }
          }
    req <- HTTP.requestOpts opts
    req # once_ Client.responseH \response -> do
      assertEqual { expected: 200, actual: IM.statusCode response }
      lenRef <- Ref.new 0
      headRef <- Ref.new ""
      tailRef <- Ref.new ""
      let r = IM.toReadable response
      r # on_ Stream.dataH \buf -> do
        sz <- Buffer.size buf
        prevLen <- Ref.read lenRef
        Ref.modify_ (_ + sz) lenRef
        s <- Buffer.toString UTF8 buf
        when (prevLen < 32) do
          Ref.modify_ (\h -> String.take 32 (h <> s)) headRef
        Ref.modify_ (\t ->
          let combined = t <> s
              n = String.length combined
          in if n > 32 then String.drop (n - 32) combined else combined
        ) tailRef
      r # once_ Stream.endH do
        gotLen <- Ref.read lenRef
        gotHead <- Ref.read headRef
        gotTail <- Ref.read tailRef
        assertEqual { expected: expectedLen, actual: gotLen }
        assertEqual { expected: String.take 32 payload, actual: gotHead }
        assertEqual { expected: String.drop (expectedLen - 32) payload, actual: gotTail }
        log ("testLargePipeEchoPost - echoed exact " <> show gotLen <> " bytes")
        killServer server
    let w = OM.toWriteable (Client.toOutgoingMessage req)
    void $ Stream.writeString w UTF8 payload
    Stream.end w
  listenTcp netServer { host: "localhost", port: 8086 }

-- | Verifies a 2 MiB rate-limited (~1 MB/s) HTTP POST echoed through `Stream.pipe`:
-- | slow senders reliably triggered prefix duplication / premature EOF races before v1.3.1.
testSlowSenderPipeEchoPost :: Effect Unit
testSlowSenderPipeEchoPost = do
  let totalChunks = 64
  let chunkBody = repeatStr 128 "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef" -- 8192 bytes
  let pad2 n = if n < 10 then "0" <> show n else show n
  let mkChunk i =
        -- Exact 32,768 bytes (32 KiB) per chunk with a unique 16-byte header tag.
        let tag = "CHUNK[" <> pad2 i <> "]======:"
            tail32k = String.drop 16 chunkBody <> chunkBody <> chunkBody <> chunkBody
        in tag <> tail32k
  let buildExpected i acc =
        if i >= totalChunks then acc
        else buildExpected (i + 1) (acc <> mkChunk i)
  let expected = buildExpected 0 ""
  let expectedLen = String.length expected
  assertEqual { expected: 2097152, actual: expectedLen }
  server <- HTTP.createServer
  server # once_ Server.requestH \req res -> do
    ServerResponse.setStatusCode 200 res
    let om = ServerResponse.toOutgoingMessage res
    OM.setHeader "Content-Type" "application/octet-stream" om
    void $ pipe (IM.toReadable req) (OM.toWriteable om)
  let netServer = Server.toNetServer server
  netServer # once_ NetServer.listeningH do
    let opts =
          { method: "POST"
          , hostname: "localhost"
          , port: 8087
          , path: "/pipe-echo-slow"
          , headers: unsafeCoerce { "Content-Length": show expectedLen }
          }
    req <- HTTP.requestOpts opts
    req # once_ Client.responseH \response -> do
      assertEqual { expected: 200, actual: IM.statusCode response }
      lenRef <- Ref.new 0
      partsRef <- Ref.new ""
      let r = IM.toReadable response
      r # on_ Stream.dataH \buf -> do
        sz <- Buffer.size buf
        Ref.modify_ (_ + sz) lenRef
        s <- Buffer.toString UTF8 buf
        Ref.modify_ (_ <> s) partsRef
      r # once_ Stream.endH do
        gotLen <- Ref.read lenRef
        got <- Ref.read partsRef
        assertEqual { expected: expectedLen, actual: gotLen }
        assertEqual { expected: String.take 64 expected, actual: String.take 64 got }
        assertEqual { expected: String.drop (expectedLen - 64) expected, actual: String.drop (gotLen - 64) got }
        assertEqual { expected: true, actual: got == expected }
        log ("testSlowSenderPipeEchoPost - echoed exact " <> show gotLen <> " bytes at ~1 MB/s")
        killServer server
    let w = OM.toWriteable (Client.toOutgoingMessage req)
    let sendNext i =
          if i >= totalChunks then Stream.end w
          else do
            void $ Stream.writeString w UTF8 (mkChunk i)
            runEffectFn2 setTimeoutImpl 32 (sendNext (i + 1))
    sendNext 0
  listenTcp netServer { host: "localhost", port: 8087 }

-- | Verifies Transfer-Encoding: chunked request body decoding and HTTP/1.1
-- | keep-alive connection reuse across two sequential requests on one socket.
testChunkedPostAndKeepAlive :: Effect Unit
testChunkedPostAndKeepAlive = do
  reqCountRef <- Ref.new 0
  server <- HTTP.createServer
  server # on_ Server.requestH \req res -> do
    n <- Ref.modify (_ + 1) reqCountRef
    bodyRef <- Ref.new ""
    let readable = IM.toReadable req
    readable # on_ Stream.dataH \buf -> do
      s <- Buffer.toString UTF8 buf
      Ref.modify_ (_ <> s) bodyRef
    readable # once_ Stream.endH do
      body <- Ref.read bodyRef
      ServerResponse.setStatusCode 200 res
      let om = ServerResponse.toOutgoingMessage res
          out = OM.toWriteable om
          reply = "req#" <> show n <> ":" <> IM.url req <> ":" <> body
      OM.setHeader "Content-Type" "text/plain" om
      void $ Stream.writeString out UTF8 reply
      Stream.end out
  let netServer = Server.toNetServer server
  netServer # once_ NetServer.listeningH do
    sock <- Socket.createConnectionTCP { host: "localhost", port: 8085 }
    let duplex = Socket.toDuplex sock
    accRef <- Ref.new ""
    stageRef <- Ref.new 1
    sock # once_ Socket.readyH do
      let req1 =
            "POST /chunked HTTP/1.1\r\n"
              <> "Host: localhost:8085\r\n"
              <> "Transfer-Encoding: chunked\r\n"
              <> "Connection: keep-alive\r\n\r\n"
              <> "5\r\nhello\r\n"
              <> "7\r\n-world!\r\n"
              <> "0\r\n\r\n"
      void $ Stream.writeString duplex UTF8 req1
    duplex # on_ Stream.dataH \buf -> do
      chunk <- Buffer.toString UTF8 buf
      all <- Ref.modify (_ <> chunk) accRef
      st <- Ref.read stageRef
      if st == 1 && String.contains (String.Pattern "req#1:/chunked:hello-world!") all && String.contains (String.Pattern "0\r\n\r\n") all then do
        Ref.write 2 stageRef
        let req2 =
              "POST /second HTTP/1.1\r\n"
                <> "Host: localhost:8085\r\n"
                <> "Content-Length: 4\r\n"
                <> "Connection: close\r\n\r\n"
                <> "ping"
        void $ Stream.writeString duplex UTF8 req2
      else if st == 2 && String.contains (String.Pattern "req#2:/second:ping") all then do
        Ref.write 3 stageRef
        log "testChunkedPostAndKeepAlive - chunked + keep-alive passed."
        Stream.end duplex
        killServer server
      else
        pure unit
  listenTcp netServer { host: "localhost", port: 8085 }

