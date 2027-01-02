-- UsefulPlatesAndTooltips: die deutschen Texte der IceHUD-Integration.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...

BIT.RegisterLocale("deDE", {
  ["Shows DoesItDiePlus DoT damage, pending cast damage, kill icons and healing predictions on IceHUD's health bars."] =
    "Zeigt Schaden über Zeit, anstehenden Zauberschaden, Tötungszeichen und Heilungsvorhersagen von DoesItDiePlus auf IceHUDs Gesundheitsleisten.",
  ["Overlays on IceHUD's vertical health bars (uses DoTInfo, HealPrediction and CastPrediction as sources)."] =
    "Einblendungen auf IceHUDs senkrechten Gesundheitsleisten (nutzt DoTInfo, HealPrediction und CastPrediction als Quellen).",
  ["Draws predictions on IceHUD's vertical health bars, masked to each bar. Uses DoTInfo, HealPrediction and CastPrediction as data sources, so a source module that is switched off stops feeding its overlay here. Overlays on Blizzard's unit frames keep each module's own settings."] =
    "Zeichnet Vorhersagen auf IceHUDs senkrechte Gesundheitsleisten, passend auf jede Leiste zugeschnitten. Nutzt DoTInfo, HealPrediction und CastPrediction als Datenquellen: ein ausgeschaltetes Quellmodul liefert seine Werte hier auch nicht mehr. Einblendungen auf Blizzards Einheitenfenstern behalten die Einstellungen des jeweiligen Moduls.",
  ["IceHUD preview for 10 seconds (sample overlays)."] =
    "IceHUD-Vorschau für 10 Sekunden (Beispiel-Einblendungen).",
  ["IceHUD is not running right now."] = "IceHUD läuft gerade nicht.",

  ["Bars"] = "Leisten",
  ["Colors & skull"] = "Farben & Totenkopf",
  ["Skull offsets"] = "Totenkopf-Position",
  ["Status"] = "Status",

  ["PLAYER BAR"] = "SPIELERLEISTE",
  ["TARGET BAR"] = "ZIELLEISTE",
  ["FOCUS BAR"] = "FOKUSLEISTE",
  ["TARGET OF TARGET (EXPERIMENTAL)"] = "ZIEL DES ZIELS (EXPERIMENTELL)",
  ["SEGMENT COLORS"] = "SEGMENTFARBEN",
  ["KILL ICON"] = "TOTENKOPF",
  ["SKULL POSITION"] = "TOTENKOPF-POSITION",
  ["Bar"] = "Leiste",
  ["Choose which IceHUD vertical bar this sample represents."] = "Wählt, welche senkrechte IceHUD-Leiste diese Vorschau zeigt.",
  ["Player"] = "Spieler",
  ["Target"] = "Ziel",
  ["Focus"] = "Fokus",
  ["Target of target"] = "Ziel des Ziels",
  ["Health"] = "Gesundheit",
  ["DoT"] = "DoT",
  ["Cast"] = "Zauber",
  ["Heal / HoT"] = "Heilung / HoT",
  ["Heal"] = "Heilung",
  ["HoT"] = "HoT",
  ["Skull"] = "Totenkopf",
  ["Hidden (disabled for this bar)"] = "Ausgeblendet (für diese Leiste aus)",
  ["No active overlays"] = "Keine aktiven Einblendungen",
  ["DoT + cast building"] = "DoT + Zauber bauen sich auf",
  ["Lethal damage (skull)"] = "Tödlicher Schaden (Totenkopf)",
  ["Incoming heal + HoT"] = "Eingehende Heilung + HoT",
  ["Plays a short IceHUD bar sequence: DoT and cast damage grow down until the skull triggers, then heals rise above health."] =
    "Spielt eine kurze IceHUD-Sequenz ab: DoT- und Zauberschaden wachsen nach unten bis zum Totenkopf, dann steigt Heilung über die Gesundheit.",
  ["Sample vertical IceHUD bar using your current colors, skull size and offsets."] =
    "Beispielhafte senkrechte IceHUD-Leiste mit Euren aktuellen Farben, Totenkopfgröße und Versätzen.",

  ["On the player bar, IceHUD can already draw direct incoming heals itself, so Incoming heals starts off there and HoT prediction starts on."] =
    "Auf der Spielerleiste kann IceHUD direkte eingehende Heilung selbst zeichnen; daher ist „Eingehende Heilung“ dort standardmäßig aus und die HoT-Vorhersage an.",
  ["DoT damage is not offered here because DoT tracking only follows target, focus and nameplates. This bar refreshes on a light timer."] =
    "Schaden über Zeit wird hier nicht angeboten, da die DoT-Verfolgung nur Ziel, Fokus und Namensplaketten verfolgt. Diese Leiste aktualisiert sich mit einem schlanken Timer.",

  ["Show on IceHUD player bar"] = "Auf IceHUD-Spielerleiste zeigen",
  ["Draws overlays on IceHUD's PlayerHealth bar."] = "Zeichnet Einblendungen auf IceHUDs Leiste PlayerHealth.",
  ["Player: HoT prediction"] = "Spieler: HoT-Vorhersage",
  ["Your heals over time still to come (plus food) above the health fill."] =
    "Eure noch ausstehende Heilung über Zeit (plus Essen) oberhalb der Gesundheitsfüllung.",
  ["Player: incoming heals"] = "Spieler: eingehende Heilung",
  ["Direct incoming heals above the health fill (IceHUD can draw these natively too)."] =
    "Direkte eingehende Heilung oberhalb der Gesundheitsfüllung (IceHUD kann diese auch selbst zeichnen).",

  ["Show on IceHUD target bar"] = "Auf IceHUD-Zielleiste zeigen",
  ["Draws overlays on IceHUD's TargetHealth bar."] = "Zeichnet Einblendungen auf IceHUDs Leiste TargetHealth.",
  ["Target: HoT prediction"] = "Ziel: HoT-Vorhersage",
  ["Your heals over time on the target."] = "Eure Heilung über Zeit auf dem Ziel.",
  ["Target: incoming heals"] = "Ziel: eingehende Heilung",
  ["Direct incoming heals above the health fill."] = "Direkte eingehende Heilung oberhalb der Gesundheitsfüllung.",
  ["Target: DoT damage"] = "Ziel: DoT-Schaden",
  ["Damage your tracked DoTs still have to deal, drawn over the health bar (counted downwards from the current health edge)."] =
    "Schaden, den Eure verfolgten DoTs noch anrichten, über die Gesundheitsleiste gezeichnet (abwärts ab der aktuellen Gesundheitskante).",
  ["Target: cast damage"] = "Ziel: Zauberschaden",
  ["Damage of the spell you are casting or channeling at the target, drawn after the DoT damage."] =
    "Schaden Eures gewirkten oder kanalisierten Zaubers auf das Ziel, nach dem DoT-Schaden gezeichnet.",
  ["Target: kill icon"] = "Ziel: Tötungszeichen",
  ["Shows a skull when the counted DoT and cast damage would kill the target."] =
    "Zeigt einen Totenkopf, wenn der gezählte DoT- und Zauberschaden das Ziel töten würde.",

  ["Show on IceHUD focus bar"] = "Auf IceHUD-Fokusleiste zeigen",
  ["Draws overlays on IceHUD's FocusHealth bar."] = "Zeichnet Einblendungen auf IceHUDs Leiste FocusHealth.",
  ["Focus: HoT prediction"] = "Fokus: HoT-Vorhersage",
  ["Your heals over time on the focus."] = "Eure Heilung über Zeit auf dem Fokus.",
  ["Focus: incoming heals"] = "Fokus: eingehende Heilung",
  ["Direct incoming heals on the focus."] = "Direkte eingehende Heilung auf den Fokus.",
  ["Focus: DoT damage"] = "Fokus: DoT-Schaden",
  ["Damage your tracked DoTs still have to deal to your focus."] =
    "Schaden, den Eure verfolgten DoTs Eurem Fokus noch zufügen.",
  ["Focus: cast damage"] = "Fokus: Zauberschaden",
  ["Damage of your cast aimed at the focus."] = "Schaden Eures auf den Fokus gerichteten Zaubers.",
  ["Focus: kill icon"] = "Fokus: Tötungszeichen",
  ["Kill icon for the focus."] = "Tötungszeichen für den Fokus.",

  ["Show on IceHUD target-of-target bar"] = "Auf IceHUD-Leiste „Ziel des Ziels“ zeigen",
  ["Off by default; draws on IceHUD's TargetTargetHealth bar."] =
    "Standardmäßig aus; zeichnet auf IceHUDs Leiste TargetTargetHealth.",
  ["Target of target: HoT prediction"] = "Ziel des Ziels: HoT-Vorhersage",
  ["Your heals over time on target of target."] = "Eure Heilung über Zeit auf dem Ziel des Ziels.",
  ["Target of target: incoming heals"] = "Ziel des Ziels: eingehende Heilung",
  ["Incoming heals on target of target."] = "Eingehende Heilung auf das Ziel des Ziels.",
  ["Target of target: cast damage"] = "Ziel des Ziels: Zauberschaden",
  ["Damage of a cast aimed at target of target."] = "Schaden eines auf das Ziel des Ziels gerichteten Zaubers.",
  ["Target of target: kill icon"] = "Ziel des Ziels: Tötungszeichen",
  ["Kill icon on target of target."] = "Tötungszeichen auf dem Ziel des Ziels.",

  ["Segments use IceHUD's own bar texture, tinted with these colors and opacities."] =
    "Die Segmente nutzen IceHUDs eigene Leistentextur und werden mit diesen Farben und Deckkraftwerten eingefärbt.",
  ["Incoming heals color"] = "Farbe der eingehenden Heilung",
  ["Color of the direct incoming-heal segment."] = "Farbe des Segments für direkte eingehende Heilung.",
  ["Incoming heals opacity"] = "Deckkraft der eingehenden Heilung",
  ["How opaque the incoming-heal segment is."] = "Deckkraft des Segments für eingehende Heilung.",
  ["HoT color"] = "HoT-Farbe",
  ["Color of the heal-over-time segment."] = "Farbe des Segments für Heilung über Zeit.",
  ["HoT opacity"] = "HoT-Deckkraft",
  ["How opaque the heal-over-time segment is."] = "Deckkraft des Segments für Heilung über Zeit.",
  ["DoT color"] = "DoT-Farbe",
  ["Color of the remaining DoT damage segment."] = "Farbe des Segments für den restlichen DoT-Schaden.",
  ["DoT opacity"] = "DoT-Deckkraft",
  ["How opaque the remaining DoT damage segment is."] = "Deckkraft des Segments für den restlichen DoT-Schaden.",
  ["Cast color"] = "Zauberfarbe",
  ["Color of the pending cast damage segment."] = "Farbe des Segments für den anstehenden Zauberschaden.",
  ["Cast opacity"] = "Zauber-Deckkraft",
  ["How opaque the pending cast damage segment is."] = "Deckkraft des Segments für den anstehenden Zauberschaden.",
  ["Skull size"] = "Größe des Totenkopfs",
  ["Size of the kill icon in pixels (default 22)."] = "Größe des Tötungszeichens in Pixeln (Standard 22).",
  ["Count DoT damage for the kill icon"] = "DoT-Schaden für das Tötungszeichen mitzählen",
  ["The kill icon appears when DoT damage (and optionally cast damage) reaches current health."] =
    "Das Tötungszeichen erscheint, wenn DoT-Schaden (und optional Zauberschaden) die aktuelle Gesundheit erreicht.",
  ["Count cast damage for the kill icon"] = "Zauberschaden für das Tötungszeichen mitzählen",
  ["Include pending cast damage in the kill-icon check."] =
    "Anstehenden Zauberschaden in die Prüfung des Tötungszeichens einbeziehen.",
  ["Test overlays"] = "Einblendungen testen",
  ["Preview for 10 s"] = "Vorschau für 10 s",
  ["Shows sample overlays on IceHUD bars that have a unit for 10 seconds. Does not save anything."] =
    "Zeigt für 10 Sekunden Beispiel-Einblendungen auf IceHUD-Leisten mit einer Einheit. Wird nicht gespeichert.",

  ["Offsets of the kill icon from the top center of each bar, in pixels. Negative Y moves it down over the bar."] =
    "Versatz des Tötungszeichens von der oberen Mitte jeder Leiste in Pixeln. Negatives Y verschiebt es nach unten über die Leiste.",
  ["Target X offset"] = "Ziel: Versatz X",
  ["Horizontal offset of the kill icon."] = "Horizontaler Versatz des Tötungszeichens.",
  ["Target Y offset"] = "Ziel: Versatz Y",
  ["Vertical offset of the kill icon."] = "Vertikaler Versatz des Tötungszeichens.",
  ["Focus X offset"] = "Fokus: Versatz X",
  ["Focus Y offset"] = "Fokus: Versatz Y",
  ["Target of target X offset"] = "Ziel des Ziels: Versatz X",
  ["Target of target Y offset"] = "Ziel des Ziels: Versatz Y",

  ["Supported IceHUD bar settings: normal (not rotated) vertical bars with standard bottom-to-top fill. Bars with Rotate bar, inverse/expand/reverse fill or masked fill are skipped on purpose so predictions never draw on the wrong edge."] =
    "Unterstützte IceHUD-Leisteneinstellungen: normale (nicht gedrehte) senkrechte Leisten mit üblicher Füllung von unten nach oben. Leisten mit gedrehter Ausrichtung, inverser/expandierender/umgekehrter Füllung oder Maskenfüllung werden bewusst übersprungen, damit Vorhersagen nie an der falschen Kante gezeichnet werden.",
  ["If the separate addon IceHUD_DIDP_Bridge is enabled, this built-in integration stands down automatically so two overlays never draw on the same bar."] =
    "Ist das separate Addon IceHUD_DIDP_Bridge aktiviert, hält sich diese eingebaute Integration automatisch zurück, damit nie zwei Einblendungen auf derselben Leiste liegen.",
  ["Commands: /upt icehud opens this page, /upt icehud test shows sample overlays for 10 seconds, /upt icehud status prints the bar states in chat."] =
    "Befehle: /upt icehud öffnet diese Seite, /upt icehud test zeigt 10 Sekunden Beispiel-Einblendungen, /upt icehud status schreibt die Leistenzustände in den Chat.",
  ["Applies Minimal, Classic or Juicy segment opacities and skull size."] = "Wendet Abschnittsdeckkraft und Totenkopfgröße von Minimal, Klassisch oder Saftig an.",
  ["Shows the detected IceHUD bar modules and their current overlay status."] = "Zeigt die erkannten IceHUD-Leisten und den Zustand ihrer Überlagerungen.",
})
