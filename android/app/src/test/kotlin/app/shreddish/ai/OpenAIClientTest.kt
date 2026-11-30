package app.shreddish.ai

import app.shreddish.core.AIError
import app.shreddish.core.ResponseKind
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.ServerSocket
import kotlin.concurrent.thread

/** Transport réseau contre un serveur local muet : annulation, délai dépassé, connexion refusée. */
class OpenAIClientTest {
    /** Serveur qui accepte la connexion, lit la requête et ne répond jamais. */
    private fun silentServer(): Pair<ServerSocket, CompletableDeferred<Unit>> {
        val server = ServerSocket(0)
        val accepted = CompletableDeferred<Unit>()
        thread(isDaemon = true) {
            runCatching {
                val socket = server.accept()
                accepted.complete(Unit)
                socket.getInputStream().read(ByteArray(65_536))
                Thread.sleep(60_000)
            }
        }
        return server to accepted
    }

    private fun client(port: Int, readTimeoutMs: Int = 30_000) =
        OpenAIClient("sk-test", "http://127.0.0.1:$port/v1", connectTimeoutMs = 2_000, readTimeoutMs = readTimeoutMs)

    @Test
    fun cancellationCutsABlockedRead() = runBlocking {
        val (server, accepted) = silentServer()
        val call = async(Dispatchers.Default) { client(server.localPort).generate(ResponseKind.DAY, "c", "{}", null) }
        withTimeout(5_000) { accepted.await() }
        val started = System.nanoTime()
        call.cancel()
        withTimeout(2_000) { runCatching { call.await() } }
        assertTrue((System.nanoTime() - started) / 1_000_000 < 1_500)
        server.close()
    }

    @Test
    fun silentServerTimesOut() = runBlocking {
        val (server, _) = silentServer()
        val error = runCatching { client(server.localPort, readTimeoutMs = 300).generate(ResponseKind.DAY, "c", "{}", null) }.exceptionOrNull()
        assertEquals(AIError.Timeout, error)
        server.close()
    }

    @Test
    fun closedPortIsOffline() = runBlocking {
        val port = ServerSocket(0).use { it.localPort }
        val error = runCatching { client(port).generate(ResponseKind.DAY, "c", "{}", null) }.exceptionOrNull()
        assertEquals(AIError.Offline, error)
    }

    @Test
    fun missingKeyNeverCallsTheNetwork() = runBlocking {
        val error = runCatching { OpenAIClient("", "http://127.0.0.1:1/v1").generate(ResponseKind.DAY, "c", "{}", null) }.exceptionOrNull()
        assertEquals(AIError.MissingKey, error)
    }
}
