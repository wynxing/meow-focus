package com.wynxing.meow_focus

/** Closed v1 display schema; no arbitrary string or account identifier. */
internal data class WidgetWire private constructor(
    val breed: String,
    val vibe: String,
    val catObservedAt: Long,
    val focusConfirmedAt: Long?,
    val focusDeadline: Long?
) {
    companion object {
        const val MAX_AGE_MS = 24L * 60 * 60 * 1000
        private const val MAX_FOCUS_MS = 120L * 60 * 1000
        private val BREEDS = setOf("orange", "calico", "ragdoll", "siamese", "british_shorthair")
        private val VIBES = setOf("resting", "needsCare", "playful")
        private val BASE_KEYS = setOf("schema", "breed", "vibe", "cat_observed_at_ms")
        private val FOCUS_KEYS = setOf("focus_confirmed_at_ms", "focus_deadline_ms")

        private fun integral(value: Any?): Long? = when (value) {
            is Int -> value.toLong()
            is Long -> value
            else -> null
        }

        fun parse(raw: Map<*, *>, now: Long): WidgetWire? {
            val hasFocus = raw.containsKey("focus_confirmed_at_ms") ||
                raw.containsKey("focus_deadline_ms")
            if (raw.keys != (if (hasFocus) BASE_KEYS + FOCUS_KEYS else BASE_KEYS) ||
                integral(raw["schema"]) != 1L) return null
            val breed = raw["breed"] as? String ?: return null
            val vibe = raw["vibe"] as? String ?: return null
            if (breed !in BREEDS || vibe !in VIBES) return null
            val observed = integral(raw["cat_observed_at_ms"]) ?: return null
            if (observed <= 0 || observed > now || now - observed >= MAX_AGE_MS) return null
            if (!hasFocus) return WidgetWire(breed, vibe, observed, null, null)
            val confirmed = integral(raw["focus_confirmed_at_ms"]) ?: return null
            val deadline = integral(raw["focus_deadline_ms"]) ?: return null
            if (confirmed <= 0 || confirmed > now || deadline <= confirmed ||
                deadline - confirmed > MAX_FOCUS_MS) return null
            return WidgetWire(breed, vibe, observed, confirmed, deadline)
        }
    }

    fun wire(): Map<String, Any> = buildMap {
        put("schema", 1)
        put("breed", breed)
        put("vibe", vibe)
        put("cat_observed_at_ms", catObservedAt)
        if (focusConfirmedAt != null && focusDeadline != null) {
            put("focus_confirmed_at_ms", focusConfirmedAt)
            put("focus_deadline_ms", focusDeadline)
        }
    }

    /** An estimate at rendering time, not a second timer or completion. */
    fun remainingMinutes(now: Long): Long? {
        val confirmed = focusConfirmedAt ?: return null
        val deadline = focusDeadline ?: return null
        if (now < confirmed) return null
        val remaining = (deadline - now).coerceAtLeast(0)
        return ((remaining + 59_999L) / 60_000L).coerceAtMost(120)
    }

    fun assetPath(now: Long): String {
        val pose = if ((remainingMinutes(now) ?: 0) > 0) "study" else "home"
        return "flutter_assets/assets/images/v2/cats/cat_${breed}_$pose.png"
    }
}
