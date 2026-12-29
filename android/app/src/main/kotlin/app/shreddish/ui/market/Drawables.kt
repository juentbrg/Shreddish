package app.shreddish.ui.market

import app.shreddish.R

// Ressources nommées par le code (`FoodArt`, pictogrammes) : références directes, gardées par le tri des ressources à la publication.

/** Dessins d'aliments (`shared/illustrations/food`, spec 035). */
internal val foodDrawables: Map<String, Int> = mapOf(
    "ail" to R.drawable.food_ail, "amandes" to R.drawable.food_amandes, "ananas" to R.drawable.food_ananas,
    "asperge" to R.drawable.food_asperge, "aubergine" to R.drawable.food_aubergine, "avocat" to R.drawable.food_avocat,
    "avoine" to R.drawable.food_avoine, "baies" to R.drawable.food_baies, "balance" to R.drawable.food_balance,
    "banane" to R.drawable.food_banane, "beurre" to R.drawable.food_beurre, "beurrecac" to R.drawable.food_beurrecac,
    "biere" to R.drawable.food_biere, "biscuit" to R.drawable.food_biscuit, "blanc" to R.drawable.food_blanc,
    "bocal" to R.drawable.food_bocal, "boeuf" to R.drawable.food_boeuf, "bonbon" to R.drawable.food_bonbon,
    "bouillon" to R.drawable.food_bouillon, "brocoli" to R.drawable.food_brocoli, "burger" to R.drawable.food_burger,
    "cacahuete" to R.drawable.food_cacahuete, "cacao" to R.drawable.food_cacao, "cafe" to R.drawable.food_cafe,
    "carotte" to R.drawable.food_carotte, "casserole" to R.drawable.food_casserole, "champignon" to R.drawable.food_champignon,
    "chips" to R.drawable.food_chips, "chocolat" to R.drawable.food_chocolat, "chou" to R.drawable.food_chou,
    "choufleur" to R.drawable.food_choufleur, "citron" to R.drawable.food_citron, "complement" to R.drawable.food_complement,
    "compote" to R.drawable.food_compote, "concombre" to R.drawable.food_concombre, "confiture" to R.drawable.food_confiture,
    "congelo" to R.drawable.food_congelo, "conserve" to R.drawable.food_conserve, "coulis" to R.drawable.food_coulis,
    "courgette" to R.drawable.food_courgette, "crevette" to R.drawable.food_crevette, "croissant" to R.drawable.food_croissant,
    "dattes" to R.drawable.food_dattes, "dinde" to R.drawable.food_dinde, "eau" to R.drawable.food_eau, "epices" to R.drawable.food_epices,
    "epinard" to R.drawable.food_epinard, "farine" to R.drawable.food_farine, "fraise" to R.drawable.food_fraise,
    "frites" to R.drawable.food_frites, "fromage" to R.drawable.food_fromage, "galette" to R.drawable.food_galette,
    "gateau" to R.drawable.food_gateau, "glace" to R.drawable.food_glace, "graines" to R.drawable.food_graines,
    "haricots" to R.drawable.food_haricots, "haricotvert" to R.drawable.food_haricotvert, "herbes" to R.drawable.food_herbes,
    "houmous" to R.drawable.food_houmous, "huile" to R.drawable.food_huile, "jambon" to R.drawable.food_jambon,
    "jus" to R.drawable.food_jus, "kiwi" to R.drawable.food_kiwi, "lait" to R.drawable.food_lait, "legumes" to R.drawable.food_legumes,
    "lentilles" to R.drawable.food_lentilles, "mais" to R.drawable.food_mais, "mangue" to R.drawable.food_mangue,
    "metre" to R.drawable.food_metre, "moutarde" to R.drawable.food_moutarde, "mozzarella" to R.drawable.food_mozzarella,
    "noix" to R.drawable.food_noix, "oeuf" to R.drawable.food_oeuf, "oeufs" to R.drawable.food_oeufs, "oignon" to R.drawable.food_oignon,
    "orange" to R.drawable.food_orange, "pain" to R.drawable.food_pain, "panier" to R.drawable.food_panier,
    "pasteque" to R.drawable.food_pasteque, "patate" to R.drawable.food_patate, "pates" to R.drawable.food_pates,
    "petitpois" to R.drawable.food_petitpois, "pizza" to R.drawable.food_pizza, "plat" to R.drawable.food_plat,
    "poire" to R.drawable.food_poire, "poireau" to R.drawable.food_poireau, "poischiche" to R.drawable.food_poischiche,
    "poisson" to R.drawable.food_poisson, "poivron" to R.drawable.food_poivron, "pomme" to R.drawable.food_pomme,
    "porc" to R.drawable.food_porc, "potiron" to R.drawable.food_potiron, "poulet" to R.drawable.food_poulet,
    "radis" to R.drawable.food_radis, "raisin" to R.drawable.food_raisin, "riz" to R.drawable.food_riz, "salade" to R.drawable.food_salade,
    "sauce" to R.drawable.food_sauce, "saucisse" to R.drawable.food_saucisse, "saumon" to R.drawable.food_saumon,
    "sel" to R.drawable.food_sel, "semoule" to R.drawable.food_semoule, "skyr" to R.drawable.food_skyr, "soda" to R.drawable.food_soda,
    "soupe" to R.drawable.food_soupe, "sucre" to R.drawable.food_sucre, "ticket" to R.drawable.food_ticket, "tofu" to R.drawable.food_tofu,
    "tomate" to R.drawable.food_tomate, "toque" to R.drawable.food_toque, "tortilla" to R.drawable.food_tortilla,
    "vin" to R.drawable.food_vin, "vinaigre" to R.drawable.food_vinaigre, "whey" to R.drawable.food_whey,
)

/** Pictogrammes au trait (`shared/illustrations/icon`). */
internal val iconDrawables: Map<String, Int> = mapOf(
    "alert" to R.drawable.ico_alert, "ban" to R.drawable.ico_ban, "basket" to R.drawable.ico_basket, "bell" to R.drawable.ico_bell,
    "bolt" to R.drawable.ico_bolt, "book" to R.drawable.ico_book, "bookf" to R.drawable.ico_bookf, "box" to R.drawable.ico_box,
    "bulb" to R.drawable.ico_bulb, "cal" to R.drawable.ico_cal, "cam" to R.drawable.ico_cam, "card" to R.drawable.ico_card,
    "chart" to R.drawable.ico_chart, "check" to R.drawable.ico_check, "clock" to R.drawable.ico_clock, "doc" to R.drawable.ico_doc,
    "dots" to R.drawable.ico_dots, "down" to R.drawable.ico_down, "drop" to R.drawable.ico_drop, "dumb" to R.drawable.ico_dumb,
    "euro" to R.drawable.ico_euro, "flag" to R.drawable.ico_flag, "flame" to R.drawable.ico_flame, "fork" to R.drawable.ico_fork,
    "gear" to R.drawable.ico_gear, "grip" to R.drawable.ico_grip, "heart" to R.drawable.ico_heart, "hist" to R.drawable.ico_hist,
    "info" to R.drawable.ico_info, "left" to R.drawable.ico_left, "list" to R.drawable.ico_list, "lock" to R.drawable.ico_lock,
    "mail" to R.drawable.ico_mail, "minus" to R.drawable.ico_minus, "moon" to R.drawable.ico_moon, "pen" to R.drawable.ico_pen,
    "phone" to R.drawable.ico_phone, "pie" to R.drawable.ico_pie, "plus" to R.drawable.ico_plus, "refresh" to R.drawable.ico_refresh,
    "right" to R.drawable.ico_right, "scan" to R.drawable.ico_scan, "search" to R.drawable.ico_search, "share" to R.drawable.ico_share,
    "shield" to R.drawable.ico_shield, "snow" to R.drawable.ico_snow, "star" to R.drawable.ico_star, "starf" to R.drawable.ico_starf,
    "sun" to R.drawable.ico_sun, "swap" to R.drawable.ico_swap, "target" to R.drawable.ico_target, "trash" to R.drawable.ico_trash,
    "up" to R.drawable.ico_up, "user" to R.drawable.ico_user, "users" to R.drawable.ico_users, "wifi" to R.drawable.ico_wifi,
    "x" to R.drawable.ico_x,
)
