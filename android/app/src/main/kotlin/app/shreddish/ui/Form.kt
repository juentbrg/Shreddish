package app.shreddish.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.UnfoldMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.TextNormalizer
import app.shreddish.ui.theme.Theme

/** Écran poussé : barre avec retour et titre, contenu défilant sur fond papier (`NavigationStack` iOS). */
@Composable
fun PushedScreen(
    title: String, back: () -> Unit, modifier: Modifier = Modifier, actions: @Composable () -> Unit = {},
    /** Faux : contenu qui défile lui-même (liste paresseuse, planning). */
    scrolls: Boolean = true,
    /** Titre en ligne dès l'ouverture (`.inline` iOS). */
    inline: Boolean = false,
    /** Feuille : libellé du bouton de fermeture (« Fermer » ou « Annuler »). */
    closeLabel: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    // Écran poussé iOS : retour rond, grand titre qui se replie au défilement.
    if (scrolls) LargeTitleColumn(title, modifier, back = back, actions = { actions() }, inline = inline, closeLabel = closeLabel, content = content)
    else LargeTitleLayout(title, modifier, back = back, actions = { actions() }, inline = inline, closeLabel = closeLabel) { scroll -> Column(scroll.fillMaxSize(), content = content) }
}

/** En-tête de page : pictogramme, titre, message (`PageHero` iOS). */
@Composable
fun PageHero(icon: ImageVector, tint: Color, title: String, message: String) {
    Row(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).padding(16.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(48.dp).background(tint, RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = Color.White)
        }
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            Text(message, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        }
    }
}

/** Section de formulaire : en-tête en capitales, carte de lignes séparées, pied explicatif (`Section` iOS). */
@Composable
fun FormSection(header: String? = null, footer: String? = null, footerContent: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    Column {
        header?.let { SectionHeader(it) }
        Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(18.dp)).padding(vertical = 4.dp), content = content)
        if (footer != null || footerContent != null) {
            Column(Modifier.padding(horizontal = 4.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                footer?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted) }
                footerContent?.invoke()
            }
        }
    }
}

@Composable
fun RowDivider() = HorizontalDivider(Modifier.padding(start = 16.dp), color = Theme.palette.line)

/** Ligne : libellé à gauche, contenu à droite. */
@Composable
fun FormRow(label: String, modifier: Modifier = Modifier, detail: String? = null, onClick: (() -> Unit)? = null, leading: ImageVector? = null, trailing: @Composable () -> Unit = {}) {
    Row(
        modifier.fillMaxWidth().heightIn(min = 48.dp).let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        leading?.let { Icon(it, null, tint = Theme.palette.ink, modifier = Modifier.padding(end = 6.dp)) }
        Column(Modifier.weight(1f)) {
            Text(label, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
            detail?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted) }
        }
        trailing()
    }
}

/** Ligne-bouton iOS : icône et libellé à l'encre, sans chevron (Ajouter, Exporter, Restaurer…). */
@Composable
fun ActionRow(label: String, icon: ImageVector, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    Row(
        modifier.fillMaxWidth().heightIn(min = 52.dp).clickable(enabled = enabled, onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(icon, null, tint = if (enabled) Theme.palette.ink else Theme.palette.muted, modifier = Modifier.size(24.dp))
        Text(label, style = MaterialTheme.typography.bodyLarge, color = if (enabled) Theme.palette.ink else Theme.palette.muted)
    }
}

@Composable
fun ChevronRow(label: String, modifier: Modifier = Modifier, detail: String? = null, value: String? = null, leading: ImageVector? = null, onClick: () -> Unit) {
    FormRow(label, modifier, detail, onClick, leading) {
        value?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted) }
        Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = Theme.palette.muted)
    }
}

@Composable
fun ToggleRow(label: String, checked: Boolean, modifier: Modifier = Modifier, detail: String? = null, onChange: (Boolean) -> Unit) {
    FormRow(label, modifier, detail, onClick = { onChange(!checked) }) {
        IOSSwitch(checked, onChange)
    }
}

/** Compteur − valeur + (`Stepper` iOS). */
@Composable
fun StepperRow(label: String, value: Int, range: IntRange, modifier: Modifier = Modifier, step: Int = 1, onChange: (Int) -> Unit) {
    FormRow(label, modifier) {
        StepperCapsule(value - step >= range.first, value + step <= range.last, { onChange((value - step).coerceIn(range)) }, { onChange((value + step).coerceIn(range)) })
    }
}

@Composable
fun StepButton(symbol: String, enabled: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.size(40.dp).background(Theme.palette.paper, RoundedCornerShape(12.dp)).clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(symbol, style = MaterialTheme.typography.titleMedium, color = if (enabled) Theme.palette.ink else Theme.palette.muted.copy(alpha = 0.4f))
    }
}

/** Choix dans une liste déroulante (`Picker` iOS, style menu). */
@Composable
fun <T> PickerRow(label: String, value: T, options: List<T>, text: @Composable (T) -> String, modifier: Modifier = Modifier, muted: Boolean = false, onChange: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    // Libellé et valeur sur une ligne chacun : la valeur longue s'abrège (…), le libellé ne se replie jamais.
    Row(
        modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { open = true }.padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(label, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink, maxLines = 1, softWrap = false)
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
            Box {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    // Menu iOS : valeur à la couleur de l'app (grise pour l'apparence, `.tint(Theme.muted)`).
                    val tint = if (muted) Theme.palette.muted else Theme.palette.accent
                    // Valeur longue (« Supermarkt oder Hypermarkt », grande police) : sur deux lignes avant de s'abréger.
                    Text(
                        text(value), style = MaterialTheme.typography.bodyLarge, color = tint, maxLines = 2, textAlign = TextAlign.End,
                        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false),
                    )
                    Icon(Icons.Outlined.UnfoldMore, null, tint = tint, modifier = Modifier.size(18.dp))
                }
                DropdownMenu(open, onDismissRequest = { open = false }) {
                    for (option in options) DropdownMenuItem(text = { Text(text(option)) }, onClick = { open = false; onChange(option) })
                }
            }
        }
    }
}

/** Choix segmenté (`.pickerStyle(.segmented)`). */
@Composable
fun <T> Segmented(value: T, options: List<T>, text: @Composable (T) -> String, modifier: Modifier = Modifier, onChange: (T) -> Unit) {
    IOSSegmented(value, options, text, modifier.padding(horizontal = 16.dp, vertical = 10.dp), onChange)
}

/** Heure « HH:mm » choisie au cadran (`DatePicker(.hourAndMinute)`). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TimeRow(label: String, minutes: Int, modifier: Modifier = Modifier, onChange: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    FormRow(label, modifier, onClick = { open = true }) {
        Text(
            Format.clock(minutes), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink,
            modifier = Modifier.background(Theme.palette.paper, RoundedCornerShape(10.dp)).padding(horizontal = 12.dp, vertical = 6.dp),
        )
    }
    if (open) {
        val state = rememberTimePickerState(minutes / 60, minutes % 60, is24Hour = true)
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { open = false },
            confirmButton = { TextButton(onClick = { open = false; onChange(state.hour * 60 + state.minute) }) { Text(stringResource(R.string.ok)) } },
            dismissButton = { TextButton(onClick = { open = false }) { Text(stringResource(R.string.annuler)) } },
            title = { Text(label) },
            // Cadran aux couleurs de l'app (piste grise des contrôles, aiguille et sélection tomate).
            text = {
                TimePicker(
                    state,
                    colors = androidx.compose.material3.TimePickerDefaults.colors(
                        clockDialColor = controlTrack(), clockDialSelectedContentColor = Theme.palette.onAccent, clockDialUnselectedContentColor = Theme.palette.ink,
                        selectorColor = Theme.palette.accent, containerColor = Theme.palette.card,
                        timeSelectorSelectedContainerColor = Theme.palette.tomatoSoft, timeSelectorUnselectedContainerColor = controlTrack(),
                        timeSelectorSelectedContentColor = Theme.palette.tomatoInk, timeSelectorUnselectedContentColor = Theme.palette.ink,
                        periodSelectorBorderColor = Theme.palette.line, periodSelectorSelectedContainerColor = Theme.palette.tomatoSoft,
                        periodSelectorSelectedContentColor = Theme.palette.tomatoInk, periodSelectorUnselectedContentColor = Theme.palette.ink,
                    ),
                )
            },
        )
    }
}

/** Champ texte sans cadre, dans une ligne de formulaire (`TextField` iOS : texte simple, indication grise). */
@Composable
fun InlineField(
    value: String, onChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier, number: Boolean = false,
    align: TextAlign = TextAlign.Start, onDone: (() -> Unit)? = null, enabled: Boolean = true,
) {
    val style = MaterialTheme.typography.bodyLarge.copy(color = Theme.palette.ink, textAlign = align)
    androidx.compose.foundation.text.BasicTextField(
        // Champ seul sur sa ligne : marge de ligne ; champ en fin de ligne : déjà dans la marge de la ligne.
        value, onChange, modifier.padding(vertical = 10.dp).padding(horizontal = if (align == TextAlign.Start) 16.dp else 0.dp),
        enabled = enabled, singleLine = true, textStyle = style, cursorBrush = androidx.compose.ui.graphics.SolidColor(Theme.palette.accent),
        keyboardOptions = KeyboardOptions(keyboardType = if (number) KeyboardType.Decimal else KeyboardType.Text, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { onDone?.invoke() }),
        decorationBox = { inner ->
            Box(contentAlignment = if (align == TextAlign.End) Alignment.CenterEnd else Alignment.CenterStart) {
                if (value.isEmpty()) Text(placeholder, style = style.copy(color = Theme.palette.muted.copy(alpha = 0.55f)), modifier = Modifier.fillMaxWidth())
                inner()
            }
        },
    )
}

/** Saisie gardée à la rotation (`rememberSaveable`) pour une valeur sérialisable, en JSON. */
fun <T : Any> jsonSaver(serializer: kotlinx.serialization.KSerializer<T>): androidx.compose.runtime.saveable.Saver<T, String> =
    androidx.compose.runtime.saveable.Saver(
        save = { kotlinx.serialization.json.Json.encodeToString(serializer, it) },
        restore = { text -> runCatching { kotlinx.serialization.json.Json.decodeFromString(serializer, text) }.getOrNull() },
    )

/** Valeur numérique saisie dans une ligne (« Calories … kcal »). */
@Composable
fun NumberRow(label: String, value: Double?, unit: String, modifier: Modifier = Modifier, digits: Int = 1, onChange: (Double?) -> Unit) {
    var text by remember(value == null) { mutableStateOf(value?.let { Format.number(it, digits) } ?: "") }
    FormRow(label, modifier) {
        InlineField(text, { text = it; onChange(Format.parse(it)) }, "0", Modifier.width(110.dp), number = true, align = TextAlign.End)
        Text(unit, color = Theme.palette.muted, style = MaterialTheme.typography.bodyMedium)
    }
}

/**
 * Liste modifiable (portage de `EditableListSection`) : ajout avec suggestions, suppression sur chaque ligne ;
 * `detail` : sous-titre d'un élément ; `open` : écran de détail.
 */
@Composable
fun EditableListSection(
    title: String, placeholder: String, items: List<String>, footer: String?, suggestions: List<String> = emptyList(),
    detail: ((String) -> String?)? = null, open: ((String) -> Unit)? = null,
    /** Libellé affiché d'une valeur enregistrée (suggestions traduites). */
    label: @Composable (String) -> String = { FoodNames.label(it) },
    onChange: (List<String>) -> Unit,
) {
    var draft by rememberSaveable { mutableStateOf("") }
    fun add(value: String) {
        val clean = value.trim()
        if (clean.isEmpty()) return
        if (items.none { TextNormalizer.basic(it) == TextNormalizer.basic(clean) }) onChange(items + clean)
        draft = ""
    }
    val query = TextNormalizer.singular(draft)
    val added = items.map { TextNormalizer.singular(it) }.toSet()
    val matches = suggestions.filter { TextNormalizer.singular(it) !in added }
        .filter { query.isEmpty() || TextNormalizer.singular(it).contains(query) || TextNormalizer.singular(label(it)).contains(query) }
        .take(if (query.isEmpty()) 8 else 12)
    FormSection(title, footer) {
        for (item in items) {
            FormRow(label(item), Modifier.testTag("item-$item"), detail = detail?.invoke(item), onClick = open?.let { { it(item) } }) {
                if (open != null) Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = Theme.palette.muted)
                IconButton(onClick = { onChange(items - item) }) {
                    Icon(Icons.Outlined.Close, stringResource(R.string.supprimer_1acf), tint = Theme.palette.muted)
                }
            }
            RowDivider()
        }
        Row(Modifier.fillMaxWidth().padding(end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            InlineField(draft, { draft = it }, placeholder, Modifier.weight(1f).testTag("$title-field"), onDone = { add(draft) })
            TextButton(onClick = { add(draft) }, enabled = draft.isNotBlank()) { Text(stringResource(R.string.ajouter), color = Theme.palette.accent) }
        }
        if (matches.isNotEmpty()) {
            Row(
                Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                for (suggestion in matches) {
                    Row(
                        Modifier.background(Theme.palette.tomatoSoft, RoundedCornerShape(50)).clickable { add(suggestion) }
                            .padding(horizontal = 14.dp, vertical = 8.dp).testTag("suggestion-$suggestion"),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(Icons.Outlined.Add, null, tint = Theme.palette.ink, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(label(suggestion), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink)
                    }
                }
            }
        }
    }
}

/** Suggestions d'autocomplétion des listes (`Suggestions` iOS). */
object Suggestions {
    val equipment = listOf(
        "Micro-ondes", "Four", "Plaques de cuisson", "Airfryer", "Robot cuiseur", "Mixeur plongeant", "Blender",
        "Autocuiseur", "Cuiseur à riz", "Cuiseur vapeur", "Poêle", "Wok", "Casserole", "Plancha", "Grill",
        "Grille-pain", "Gaufrier", "Croque-monsieur", "Mijoteuse", "Robot pâtissier", "Balance de cuisine",
        "Mandoline", "Hachoir", "Boîtes de conservation",
    )
    val supplements = listOf(
        "Whey", "Isolat de whey", "Caséine", "Protéine végétale", "Créatine", "Gainer", "Barres protéinées",
        "Oméga-3", "Vitamine D", "Multivitamines", "Magnésium", "Zinc", "BCAA", "Électrolytes", "Caféine",
    )
    /** Les 14 allergènes à déclaration obligatoire dans l'UE. */
    val allergens = listOf(
        "Gluten", "Crustacés", "Œufs", "Poisson", "Arachide", "Soja", "Lait", "Fruits à coque", "Céleri",
        "Moutarde", "Sésame", "Sulfites", "Lupin", "Mollusques",
    )
    /** Libellé affiché d'une valeur enregistrée (en français) : traduit si c'est un nom connu (`FoodNames`). */
    @Composable
    fun label(value: String): String = FoodNames.label(value)

    val foods = listOf(
        "Poulet", "Dinde", "Bœuf", "Steak haché", "Porc", "Jambon", "Saumon", "Thon", "Cabillaud", "Crevettes",
        "Œufs", "Tofu", "Lentilles", "Pois chiches", "Haricots rouges", "Riz", "Pâtes", "Pommes de terre",
        "Patate douce", "Quinoa", "Semoule", "Flocons d'avoine", "Pain complet", "Brocoli", "Courgette",
        "Épinards", "Haricots verts", "Carottes", "Poivron", "Champignons", "Tomate", "Avocat", "Banane",
        "Pomme", "Fruits rouges", "Skyr", "Fromage blanc", "Yaourt grec", "Fromage", "Lait", "Beurre de cacahuète",
        "Amandes", "Chocolat noir", "Coriandre", "Oignon", "Ail", "Champignons de Paris", "Aubergine", "Chou-fleur",
    )
}

/**
 * Noms d'aliments, de compléments et d'équipements traduits à l'affichage (`FoodNames` iOS, QA 2026-12-14) :
 * suggestions des préférences et produits du catalogue de prix. La valeur enregistrée reste en français (allergènes,
 * génération, courses) ; un nom libre (saisi, venu de l'IA, table Ciqual) s'affiche tel quel. Clés et libellés générés
 * depuis le catalogue iOS (`food_name_keys`, `food_name_labels`, commentaire « Nom d'aliment »).
 */
object FoodNames {
    /** Suffixes des lignes surgelées ou congelées à la maison (`ManualStock`), libellés des choix du stock en minuscules. */
    private val suffixes = listOf(" · surgelé" to R.string.surgele, " · congelé" to R.string.congele)
    private var cache: Pair<java.util.Locale, Map<String, String>>? = null

    private fun table(context: android.content.Context): Map<String, String> {
        val locale = context.resources.configuration.locales[0]
        cache?.takeIf { it.first == locale }?.let { return it.second }
        val keys = context.resources.getStringArray(R.array.food_name_keys)
        val labels = context.resources.getStringArray(R.array.food_name_labels)
        return keys.zip(labels).toMap().also { cache = locale to it }
    }

    fun label(context: android.content.Context, name: String): String {
        val table = table(context)
        for ((suffix, word) in suffixes) if (name.endsWith(suffix)) {
            val base = table[name.removeSuffix(suffix)] ?: return name
            return "$base · ${context.getString(word).lowercase(context.resources.configuration.locales[0])}"
        }
        return table[name] ?: name
    }

    @Composable
    fun label(name: String): String = label(androidx.compose.ui.platform.LocalContext.current, name)
}
