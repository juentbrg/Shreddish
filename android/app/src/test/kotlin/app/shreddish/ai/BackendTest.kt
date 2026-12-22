package app.shreddish.ai

import app.shreddish.core.AIError
import app.shreddish.core.QuotaKind
import app.shreddish.core.RedeemFailure
import app.shreddish.core.ResponseKind
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.ServerSocket
import java.net.Socket
import java.time.Instant
import java.util.Collections
import kotlin.concurrent.thread

/** Client du serveur Shreddish contre un faux serveur local (spec 031) : jeton, ticket, réenregistrement, refus. */
class BackendTest {
    /** Requête reçue : méthode, chemin, en-têtes (noms en minuscules), corps. */
    data class Request(val method: String, val path: String, val headers: Map<String, String>, val body: String)

    /** Serveur HTTP minimal : une réponse (statut, corps) par requête, choisie par `answer`. */
    private class FakeServer(val answer: (Request) -> Pair<Int, String>) {
        val socket = ServerSocket(0)
        val requests: MutableList<Request> = Collections.synchronizedList(mutableListOf())
        val url get() = "http://127.0.0.1:${socket.localPort}/"

        init {
            thread(isDaemon = true) {
                while (!socket.isClosed) {
                    val client = runCatching { socket.accept() }.getOrNull() ?: break
                    thread(isDaemon = true) { client.use(::serve) }
                }
            }
        }

        private fun serve(client: Socket) {
            val input = client.getInputStream().bufferedReader()
            val (method, path) = input.readLine().split(" ")
            val headers = generateSequence { input.readLine()?.takeIf { it.isNotEmpty() } }
                .associate { it.substringBefore(':').trim().lowercase() to it.substringAfter(':').trim() }
            val length = headers["content-length"]?.toInt() ?: 0
            val body = CharArray(length).also { var read = 0; while (read < length) read += input.read(it, read, length - read) }.concatToString()
            val request = Request(method, path, headers, body)
            requests += request
            val (status, response) = answer(request)
            val bytes = response.toByteArray()
            client.getOutputStream().apply {
                write("HTTP/1.1 $status X\r\nContent-Type: application/json\r\nContent-Length: ${bytes.size}\r\nConnection: close\r\n\r\n".toByteArray())
                write(bytes)
                flush()
            }
        }
    }

    private class MemoryTokens(var token: String? = null) : InstallTokenStore {
        override fun read() = token
        override fun write(token: String?) { this.token = token }
    }

    private class MemoryAccess(var end: Instant? = null) : AccessStore {
        override fun read() = end
        override fun write(end: Instant?) { this.end = end }
    }

    private val ticket = """{"kind":"week","limit":3,"used":1,"remaining":2,"ticket":{"id":"7f1c0f6e-4b5a-4c33-9c1e-2d4b8a1e9f00","kind":"week","max_calls":150,"expires_at":"2026-12-04T10:15:00Z"}}"""
    private val answer = """{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"{\"ok\":true}"}]}]}"""

    @Test
    fun actionRegistersOnceAndReusesItsTicket() = runBlocking {
        val server = FakeServer { r ->
            when (r.path) {
                "/v1/installs" -> 201 to """{"install_id":"i","token":"tok-1"}"""
                "/v1/quota/consume" -> 200 to ticket
                else -> 200 to answer
            }
        }
        val tokens = MemoryTokens()
        val backend = Backend(server.url, tokens, MemoryAccess())
        val client = backend.client(QuotaKind.WEEK)
        assertEquals("""{"ok":true}""", client.generate(ResponseKind.WEEK, "consignes", "{}", null))
        assertEquals("""{"ok":true}""", client.generate(ResponseKind.FOOD_MATCH, "consignes", "{}", null))
        assertEquals(listOf("/v1/installs", "/v1/quota/consume", "/v1/ai/responses", "/v1/ai/responses"), server.requests.map { it.path })
        assertEquals("""{"platform":"android"}""", server.requests[0].body)
        assertEquals("""{"kind":"week"}""", server.requests[1].body)
        for (call in server.requests.drop(1)) assertEquals("Bearer tok-1", call.headers["authorization"])
        for (call in server.requests.drop(2)) assertEquals("7f1c0f6e-4b5a-4c33-9c1e-2d4b8a1e9f00", call.headers["x-shreddish-ticket"])
        // Consignes du serveur : jamais envoyées par l'app.
        assertTrue(server.requests.drop(2).none { "consignes" in it.body })
        assertEquals("tok-1", tokens.token)
        server.socket.close()
    }

    @Test
    fun rejectedTokenRegistersAgainOnce() = runBlocking {
        val server = FakeServer { r ->
            when {
                r.path == "/v1/installs" -> 201 to """{"install_id":"i","token":"tok-2"}"""
                r.headers["authorization"] == "Bearer old" -> 401 to """{"error":{"code":"unauthenticated","message":"m"}}"""
                else -> 200 to ticket
            }
        }
        val tokens = MemoryTokens("old")
        Backend(server.url, tokens, MemoryAccess()).client(QuotaKind.DAY)
        assertEquals(listOf("/v1/quota/consume", "/v1/installs", "/v1/quota/consume"), server.requests.map { it.path })
        assertEquals("tok-2", tokens.token)
        server.socket.close()
    }

    @Test
    fun refusalWithoutAccessForgetsTheLocalAccess() = runBlocking {
        val server = FakeServer { 402 to """{"error":{"code":"subscription_required","message":"m"}}""" }
        val access = MemoryAccess(Instant.now().plusSeconds(3600))
        val backend = Backend(server.url, MemoryTokens("tok"), access)
        assertTrue(backend.hasAccess())
        val error = runCatching { backend.client(QuotaKind.MEAL) }.exceptionOrNull()
        assertEquals(AIError.AccessRequired, error)
        assertNull(access.end)
        assertTrue(!backend.hasAccess())
        server.socket.close()
    }

    @Test
    fun redeemKeepsTheAccessEndOrSaysWhy() = runBlocking {
        var status = 200
        val server = FakeServer { r ->
            if (r.path == "/v1/invites/redeem") status to when (status) {
                200 -> """{"entitlement":"subscribed","expires_at":"2027-01-03T09:30:12.5Z"}"""
                400 -> """{"error":{"code":"invite_invalid","message":"m"}}"""
                else -> """{"error":{"code":"rate_limited","message":"m"}}"""
            } else 200 to "{}"
        }
        val access = MemoryAccess()
        val backend = Backend(server.url, MemoryTokens("tok"), access)
        assertNull(backend.redeem(" abcd-efgh-jkmn "))
        assertEquals("""{"code":"ABCD-EFGH-JKMN"}""", server.requests.last().body)
        assertEquals(Instant.parse("2027-01-03T09:30:12.5Z"), access.end)
        status = 400
        assertEquals(RedeemFailure.INVALID, backend.redeem("ZZZZ"))
        status = 429
        assertEquals(RedeemFailure.TOO_MANY_ATTEMPTS, backend.redeem("ZZZZ"))
        server.socket.close()
        val closed = Backend("http://127.0.0.1:${ServerSocket(0).use { it.localPort }}", MemoryTokens("tok"), MemoryAccess())
        assertEquals(RedeemFailure.UNREACHABLE, closed.redeem("ZZZZ"))
    }

    @Test
    fun purchaseIsSentOncePerInstallAndPurchase() = runBlocking {
        var status = 200
        val server = FakeServer { r ->
            when {
                r.path == "/v1/installs" -> 201 to """{"install_id":"i","token":"tok-2"}"""
                r.headers["authorization"] == "Bearer old" -> 401 to """{"error":{"code":"unauthenticated","message":"m"}}"""
                else -> status to """{"entitlement":"subscribed","expires_at":"2027-01-03T09:30:00Z"}"""
            }
        }
        val tokens = MemoryTokens("tok")
        val access = MemoryAccess()
        val backend = Backend(server.url, tokens, access, proofs = MemoryProofStore())
        val before = Instant.parse("2027-01-01T00:00:00Z")
        // Serveur en panne : rien de gardé, la preuve repart au prochain essai.
        status = 503
        assertTrue(!backend.sendPurchase("pt-1", before))
        status = 200
        assertTrue(backend.sendPurchase("pt-1", before))
        assertEquals("/v1/entitlements/verify", server.requests.last().path)
        assertEquals("""{"store":"google_play","purchase_token":"pt-1"}""", server.requests.last().body)
        assertEquals("Bearer tok", server.requests.last().headers["authorization"])
        assertEquals(Instant.parse("2027-01-03T09:30:00Z"), access.end)
        // Même couple : pas de nouvel envoi.
        val sent = server.requests.size
        assertTrue(backend.sendPurchase("pt-1", before))
        assertEquals(sent, server.requests.size)
        // Nouvel achat, puis nouvelle installation (jeton révoqué) : envoyés à nouveau.
        assertTrue(backend.sendPurchase("pt-2", before))
        assertEquals(sent + 1, server.requests.size)
        tokens.token = "old"
        assertTrue(backend.sendPurchase("pt-2", before))
        assertEquals(listOf("/v1/entitlements/verify", "/v1/installs", "/v1/entitlements/verify"), server.requests.drop(sent + 1).map { it.path })
        assertEquals("tok-2", tokens.token)
        server.socket.close()
    }

    /** Renouvellement : même jeton d'achat ; fin d'accès connue passée → preuve renvoyée (2026-12-22). */
    @Test
    fun purchaseIsSentAgainOnceTheKnownAccessEnded() = runBlocking {
        var end = "2027-01-03T09:30:00Z"
        val server = FakeServer { 200 to """{"entitlement":"subscribed","expires_at":"$end"}""" }
        val access = MemoryAccess()
        val backend = Backend(server.url, MemoryTokens("tok"), access)
        assertTrue(backend.sendPurchase("pt", Instant.parse("2026-12-22T00:00:00Z")))
        assertTrue(backend.sendPurchase("pt", Instant.parse("2027-01-03T09:29:00Z")))
        assertEquals(1, server.requests.size)
        end = "2027-02-03T09:30:00Z"
        assertTrue(backend.sendPurchase("pt", Instant.parse("2027-01-03T09:31:00Z")))
        assertEquals(2, server.requests.size)
        assertEquals(Instant.parse(end), access.end)
        assertTrue(backend.sendPurchase("pt", Instant.parse("2027-01-03T09:32:00Z")))
        assertEquals(2, server.requests.size)
        server.socket.close()
    }

    private val refusal = 402 to """{"error":{"code":"subscription_required","message":"m"}}"""

    /** Abonné refusé (402) : preuve déjà envoyée renvoyée, action relancée une fois, sans boucle (2026-12-22). */
    @Test
    fun refusedSubscriberSendsTheProofAgainAndRetriesOnce() = runBlocking {
        val end = Instant.now().plusSeconds(3600)
        var known = true
        var renewedAtGoogle = true
        val server = FakeServer { r ->
            when (r.path) {
                "/v1/entitlements/verify" -> if (renewedAtGoogle) { known = true; 200 to """{"entitlement":"subscribed","expires_at":"$end"}""" } else 200 to """{"entitlement":"none","expires_at":null}"""
                "/v1/quota/consume" -> if (known) 200 to ticket else refusal
                else -> if (known) 200 to answer else refusal
            }
        }
        val backend = Backend(server.url, MemoryTokens("tok"), MemoryAccess())
        assertTrue(backend.sendPurchase("pt"))
        // Renouvellement non vu par le serveur : même preuve renvoyée, puis second essai.
        known = false
        server.requests.clear()
        val client = backend.client(QuotaKind.DAY) { backend.resendPurchase("pt") }
        assertEquals(listOf("/v1/quota/consume", "/v1/entitlements/verify", "/v1/quota/consume"), server.requests.map { it.path })
        assertTrue(backend.hasAccess())
        assertEquals("""{"ok":true}""", client.generate(ResponseKind.DAY, "consignes", "{}", null))
        // Abonnement échu entre le ticket et son appel : même reprise.
        val running = backend.client(QuotaKind.DAY) { backend.resendPurchase("pt") }
        known = false
        server.requests.clear()
        assertEquals("""{"ok":true}""", running.generate(ResponseKind.DAY, "consignes", "{}", null))
        assertEquals(listOf("/v1/ai/responses", "/v1/entitlements/verify", "/v1/ai/responses"), server.requests.map { it.path })
        // Google aussi le dit échu : refus après un seul renvoi, sans second essai.
        known = false
        renewedAtGoogle = false
        server.requests.clear()
        assertEquals(AIError.AccessRequired, runCatching { backend.client(QuotaKind.DAY) { backend.resendPurchase("pt") } }.exceptionOrNull())
        assertEquals(listOf("/v1/quota/consume", "/v1/entitlements/verify"), server.requests.map { it.path })
        server.socket.close()
    }

    /** Serveur qui refuse encore après la preuve : un seul nouvel essai. Sans abonnement : aucun. */
    @Test
    fun refusalIsNeverRetriedTwice() = runBlocking {
        val server = FakeServer { r ->
            if (r.path == "/v1/entitlements/verify") 200 to """{"entitlement":"subscribed","expires_at":"${Instant.now().plusSeconds(3600)}"}""" else refusal
        }
        val backend = Backend(server.url, MemoryTokens("tok"), MemoryAccess())
        assertEquals(AIError.AccessRequired, runCatching { backend.client(QuotaKind.WEEK) { backend.resendPurchase("pt") } }.exceptionOrNull())
        assertEquals(listOf("/v1/quota/consume", "/v1/entitlements/verify", "/v1/quota/consume"), server.requests.map { it.path })
        assertTrue(!backend.hasAccess())
        server.requests.clear()
        assertEquals(AIError.AccessRequired, runCatching { backend.client(QuotaKind.WEEK) { false } }.exceptionOrNull())
        assertEquals(1, server.requests.size)
        server.socket.close()
    }

    /** Relecture au lancement sans accès : preuve oubliée, renvoyée à la relecture suivante des achats. */
    @Test
    fun launchWithoutAccessForgetsTheSentProof() = runBlocking {
        val server = FakeServer { r ->
            if (r.path == "/v1/quota") 200 to """{"day":"2026-12-22","entitlement":"none","expires_at":null,"kinds":{}}"""
            else 200 to """{"entitlement":"subscribed","expires_at":"${Instant.now().plusSeconds(3600)}"}"""
        }
        val backend = Backend(server.url, MemoryTokens("tok"), MemoryAccess())
        assertTrue(backend.sendPurchase("pt"))
        backend.refreshAccess()
        assertTrue(backend.sendPurchase("pt"))
        assertEquals(listOf("/v1/entitlements/verify", "/v1/quota", "/v1/entitlements/verify"), server.requests.map { it.path })
        server.socket.close()
    }

    @Test
    fun accessIsReadAtLaunchOnlyOnceRegistered() = runBlocking {
        val server = FakeServer { 200 to """{"day":"2026-12-04","entitlement":"none","expires_at":null,"kinds":{}}""" }
        val access = MemoryAccess(Instant.now().plusSeconds(3600))
        Backend(server.url, MemoryTokens(), access).refreshAccess()
        assertTrue(server.requests.isEmpty())
        Backend(server.url, MemoryTokens("tok"), access).refreshAccess()
        assertEquals("GET", server.requests.single().method)
        assertNull(access.end)
        server.socket.close()
    }

    /** « Supprimer toutes mes données » (spec 032 S-10) : jeton et accès oubliés même hors réseau, jamais réenregistré. */
    @Test
    fun erasingDeletesTheInstallAndForgetsTokenAndAccess() = runBlocking {
        val server = FakeServer { 204 to "" }
        val tokens = MemoryTokens("tok")
        val access = MemoryAccess(Instant.now().plusSeconds(3600))
        val backend = Backend(server.url, tokens, access)
        backend.forgetInstall()?.let { backend.deleteInstall(it) }
        val request = server.requests.single()
        assertEquals("DELETE" to "/v1/installs/me", request.method to request.path)
        assertEquals("Bearer tok", request.headers["authorization"])
        assertNull(tokens.token)
        assertNull(access.end)
        assertTrue(!backend.hasAccess())
        assertNull(backend.forgetInstall())
        assertEquals(1, server.requests.size)
        server.socket.close()

        val offline = MemoryTokens("tok")
        val unreachable = Backend("http://127.0.0.1:1/", offline, MemoryAccess(), connectTimeoutMs = 500)
        unreachable.forgetInstall()?.let { unreachable.deleteInstall(it) }
        assertNull(offline.token)
    }

    /** « Signaler ce repas » : jeton d'installation, 201 vide accepté ; limite, refus et panne : échec dit à l'utilisateur. */
    @Test
    fun mealReportIsSentWithTheInstallToken() = runBlocking {
        var status = 201
        val server = FakeServer { r -> if (r.path == "/v1/installs") 201 to """{"install_id":"i","token":"tok-2"}""" else if (r.headers["authorization"] == "Bearer old") 401 to "" else status to "" }
        val meal = app.shreddish.core.MealDTO(app.shreddish.core.MealType.DINNER, "Soupe", emptyList(), prepMinutes = 5, kcal = 1.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0)
        val backend = Backend(server.url, MemoryTokens("old"), MemoryAccess())
        assertTrue(backend.report(app.shreddish.core.ReportReason.WRONG, meal, "trop de sel"))
        assertEquals(listOf("/v1/ai/reports", "/v1/installs", "/v1/ai/reports"), server.requests.map { it.path })
        assertEquals("Bearer tok-2", server.requests.last().headers["authorization"])
        assertEquals("""{"reason":"wrong","content":"Soupe","comment":"trop de sel"}""", server.requests.last().body)
        for (code in listOf(400, 429, 503)) { status = code; assertTrue(!backend.report(app.shreddish.core.ReportReason.WRONG, meal, "")) }
        server.socket.close()
        assertTrue(!Backend("http://127.0.0.1:1/", MemoryTokens("tok"), MemoryAccess(), connectTimeoutMs = 500).report(app.shreddish.core.ReportReason.OTHER, meal, ""))
    }
}
