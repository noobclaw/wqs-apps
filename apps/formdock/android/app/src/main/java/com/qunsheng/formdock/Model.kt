package com.qunsheng.formdock

import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.util.UUID

fun uid() = UUID.randomUUID().toString()

@Serializable data class Point(val x: Float, val y: Float)
enum class Ink(val argb: Int) { BLACK(0xff171a1f.toInt()), BLUE(0xff173e78.toInt()), SLATE(0xff27535b.toInt()) }
@Serializable data class Signature(
    val name: String, val ink: Ink, val strokes: List<List<Point>>, val initials: Boolean
) {
    fun validate() {
        require(name.isNotBlank() && name.length <= 100 && strokes.isNotEmpty())
        strokes.forEach { line ->
            require(line.size >= 2 && line.all { it.x in 0f..1f && it.y in 0f..1f })
        }
    }
}

@Serializable data class Profile(val name: String, val entries: Map<String, String>)
@Serializable data class Vault(val version: Int, val profiles: List<Profile>, val signatures: List<Signature>) {
    fun encode() = Json.encodeToString(this)
    companion object {
        fun decode(raw: String): Vault = Json.decodeFromString<Vault>(raw).also { v ->
            require(v.version == 1)
            require(v.profiles.distinctBy { it.name }.size == v.profiles.size)
            v.profiles.forEach { p ->
                require(p.name.isNotBlank() && p.name.length <= 100)
                require(p.entries.all { (k, s) -> k.isNotBlank() && k.length <= 100 && s.isNotBlank() && s.length <= 500 })
            }
            v.signatures.forEach { it.validate() }
        }
    }
}

@Serializable data class Field(
    val page: Int, val text: String = "", val signature: Signature? = null,
    val check: Boolean = false, val reused: Boolean = false,
    val x: Float = .1f, val y: Float = .45f,
    val w: Float = if (check) .048f else .5f,
    val h: Float = if (signature != null) .11f else .04f,
    val id: String = uid()
) {
    fun place(left: Float = x, top: Float = y, width: Float = w, height: Float = h): Field {
        val nw = width.coerceIn(.025f, 1f)
        val nh = height.coerceIn(.015f, 1f)
        return copy(x = left.coerceIn(0f, 1f - nw), y = top.coerceIn(0f, 1f - nh), w = nw, h = nh)
    }

    fun duplicate(targets: Iterable<Int>, pages: Int) = targets.toSet().filter { it != page }.map {
        require(it in 1..pages)
        copy(page = it, id = uid())
    }
}

fun pageRange(value: String, pages: Int): Set<Int> = value.split(',').flatMap { chunk ->
    val ends = chunk.split('-').map { it.trim().toInt() }
    require(ends.size <= 2 && ends.first() in 1..pages && ends.last() in ends.first()..pages)
    ends.first()..ends.last()
}.toSet()

enum class Mark { BLANK, FILLED, SIGNED }
class Inspection(pages: Int, fields: List<Field>) {
    private val byPage = fields.groupBy { it.page }
    val marks = (1..pages).map { page ->
        when {
            page !in byPage -> Mark.BLANK
            byPage.getValue(page).any { it.signature != null } -> Mark.SIGNED
            else -> Mark.FILLED
        }
    }
    val blankPages = (1..pages).filter { marks[it - 1] == Mark.BLANK }
    val filledPages = pages - blankPages.size
    val hasSignature = Mark.SIGNED in marks
    val ready = blankPages.isEmpty() && hasSignature
}

data class Draft(
    val hash: String, val name: String, val pages: Int, val hasDigitalSignature: Boolean,
    val fields: List<Field> = emptyList(), val modified: Long = System.currentTimeMillis()
) {
    val inspection = Inspection(pages, fields)
}

fun canExport(hash: String, exported: Set<String>, pro: Boolean) =
    pro || hash in exported || exported.size < 2

fun shouldReview(count: Int, isNew: Boolean, now: Long, first: Long, last: Long,
                 error: Boolean, paywall: Boolean) =
    count == 2 && isNew && !error && !paywall && now - first >= 300_000L &&
        (last == 0L || now - last >= 30L * 86_400_000)
