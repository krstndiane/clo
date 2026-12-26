package app.clo

import kotlin.math.abs
import kotlin.math.min

/** A colour CLO can name, and how it sits beside others. */
data class Tone(
    val name: String,
    /** The colour of cloth, not interface styling, so it isn't a design token. */
    val hex: Int,
    /** Degrees on the colour wheel. Null for neutrals, which go with everything. */
    val hue: Double?,
) {
    companion object {
        val all = listOf(
            Tone("Black", 0x1F1D1C, null), Tone("Charcoal", 0x474747, null), Tone("Grey", 0x9A9A9A, null), Tone("White", 0xFCFCFA, null),
            Tone("Cream", 0xF1E7D3, null), Tone("Beige", 0xD3BC97, null), Tone("Brown", 0x6B4530, null), Tone("Navy", 0x1F2A44, null),
            Tone("Indigo", 0x34435E, null),
            Tone("Blue", 0x5B8BC4, 212.0), Tone("Teal", 0x2E7F80, 180.0), Tone("Green", 0x4F8E54, 125.0), Tone("Dark green", 0x2B4A33, 135.0),
            Tone("Sage", 0x9CA88A, 84.0), Tone("Olive", 0x6D6B3A, 58.0), Tone("Yellow", 0xE3B93C, 45.0), Tone("Orange", 0xD97A35, 25.0),
            Tone("Red", 0xB3262B, 358.0), Tone("Burgundy", 0x682331, 348.0), Tone("Pink", 0xE39DB0, 344.0), Tone("Purple", 0x77559B, 269.0),
        )

        private val named: Map<String, Tone> = all.associateBy { it.name.lowercase() }.let { base ->
            // Words people type.
            base + mapOf(
                "denim" to "indigo", "gray" to "grey", "khaki" to "beige", "tan" to "beige", "ivory" to "cream", "off-white" to "cream", "off white" to "cream",
                "maroon" to "burgundy", "wine" to "burgundy", "mustard" to "yellow", "gold" to "yellow", "lilac" to "purple", "violet" to "purple",
                "lavender" to "purple", "mint" to "sage", "sky blue" to "blue", "light blue" to "blue", "dark blue" to "navy", "peach" to "orange",
                "rust" to "orange", "coral" to "red", "chocolate" to "brown", "silver" to "grey",
            ).mapValues { base.getValue(it.value) }
        }

        /** "Cream, black" is two tones. Words CLO doesn't know are left out. */
        fun parse(text: String): List<Tone> = text.lowercase().split(',', '/', '&', '+').mapNotNull { named[it.trim()] }

        /**
         * Main colours only: a black stripe on a cream knit doesn't count against it.
         * 0.4 sits well, 0 is unknown or neither, -0.7 pulls apart. Small next to weather, which moves a piece by 2 to 4.
         */
        fun match(a: List<Tone>, b: List<Tone>): Double {
            val x = a.firstOrNull() ?: return 0.0
            val y = b.firstOrNull() ?: return 0.0
            if (x.hue == null || y.hue == null) return if (x.hue == null && y.hue == null) 0.25 else 0.4
            val apart = min(abs(x.hue - y.hue), 360 - abs(x.hue - y.hue))
            return when { apart < 35 -> 0.3; apart < 70 -> 0.0; apart < 150 -> -0.7; else -> -0.4 }
        }
    }
}
