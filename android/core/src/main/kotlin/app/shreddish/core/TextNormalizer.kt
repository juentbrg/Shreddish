package app.shreddish.core

import java.text.Normalizer
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/** Normalisation des noms d'aliments (portage de `TextNormalizer.swift`) : exclusions, clés de courses. */
object TextNormalizer {
    private const val CAPACITY = 8192
    private val basicMemo = ConcurrentHashMap<String, String>()
    private val singularMemo = ConcurrentHashMap<String, String>()
    private val wordsMemo = ConcurrentHashMap<String, List<String>>()

    private fun <V : Any> ConcurrentHashMap<String, V>.memo(key: String, compute: (String) -> V): V {
        get(key)?.let { return it }
        if (size >= CAPACITY) clear()
        return compute(key).also { put(key, it) }
    }

    // Espaces Unicode, insécables compris, comme `\s` ICU côté Swift (`[\t\n\f\r\p{Z}]`). Pas de `(?U)` : refusé
    // par les expressions régulières d'Android (ICU), qui ne lèvent l'erreur qu'à l'exécution sur l'appareil.
    private const val SPACE = """[\s\p{Z}]"""
    private val emDash = Regex("""$SPACE*[—–]$SPACE+""")
    private val dashEm = Regex("""$SPACE+[—–]$SPACE*""")

    /** Sans tiret cadratin ni demi-cadratin : incise « a — b » → « a, b », plage « 2–3 » → « 2-3 ». */
    fun withoutDashes(text: String): String {
        if (!text.contains('—') && !text.contains('–')) return text
        return text.replace(emDash, ", ").replace(dashEm, ", ").replace('—', '-').replace('–', '-')
    }

    private val marks = Regex("""\p{Mn}+""")

    /** Minuscules, sans accents ni ligatures, espaces multiples réduits. */
    fun basic(text: String): String = basicMemo.memo(text) { raw ->
        val replaced = raw.replace("œ", "oe").replace("Œ", "oe").replace("æ", "ae").replace("Æ", "ae").replace("’", "'")
        val folded = Normalizer.normalize(replaced, Normalizer.Form.NFD).replace(marks, "")
        folded.lowercase(Locale.FRENCH).replace("ß", "ss").split(' ', '\t', '\n', '\r', '\u000B', '\u000C', ' ', ' ', ' ', ' ', ' ', ' ', ' ', '　', '\u0085', ' ', ' ', ' ', ' ', ' ', ' ', ' ', ' ', ' ', ' ')
            .filter { it.isNotEmpty() }
            .joinToString(" ")
    }

    /** Mots au singulier, ponctuation retirée : « Beurre d'arachides, » → [beurre, d, arachide]. */
    fun words(text: String): List<String> = wordsMemo.memo(text) { raw ->
        val letters = buildString { basic(raw).forEach { append(if (it.isLetter() || FoodMatcher.isNumber(it)) it else ' ') } }
        singular(letters).split(' ').filter { it.isNotEmpty() }
    }

    /** Les mots de `needle` se suivent dans `text` : « lait » dans « lait demi-écrémé », pas dans « laitue ». */
    fun containsWords(text: String, needle: String): Boolean {
        val haystack = words(text)
        val target = words(needle)
        if (target.isEmpty() || haystack.size < target.size) return false
        return (0..haystack.size - target.size).any { haystack.subList(it, it + target.size) == target }
    }

    /** `basic` puis singulier simple par mot de plus de 3 lettres : « ux » → « u », « s » final retiré (sauf « ss »). */
    fun singular(text: String): String = singularMemo.memo(text) { raw ->
        basic(raw).split(' ').filter { it.isNotEmpty() }.joinToString(" ") { word ->
            when {
                word.codePointCount(0, word.length) <= 3 -> word
                word.endsWith("ux") -> word.dropLast(1)
                word.endsWith("s") && !word.endsWith("ss") -> word.dropLast(1)
                else -> word
            }
        }
    }
}
