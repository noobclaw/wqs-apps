package com.qunsheng.rechecklog

import java.time.Instant
import java.util.UUID
import kotlinx.serialization.Serializable

fun uid() = UUID.randomUUID().toString()
fun utc() = Instant.now().toString()

@Serializable enum class Status { OPEN, REOPENED, VERIFIED }
@Serializable enum class Tool { PIN, ARROW, CIRCLE }
@Serializable enum class Paper(val w: Int, val h: Int) { LETTER(612, 792), A4(595, 842) }

@Serializable data class Mark(val tool: Tool, val x: Float, val y: Float)
@Serializable data class Photo(val id: String = uid(), val time: String = utc(), val marks: List<Mark> = emptyList())
@Serializable data class Visit(
    val number: Int,
    val time: String = utc(),
    val status: Status = Status.OPEN,
    val note: String = "",
    val photos: List<Photo> = emptyList()
)
@Serializable data class Issue(
    val number: Int, val title: String, val room: String, val trade: String,
    val visits: List<Visit>
) {
    val tag get() = "#" + number.toString().padStart(3, '0')
    val latest get() = visits.last()
    val statusVisit get() = visits.lastOrNull { it.status != Status.OPEN } ?: visits.first()
    val verified get() = latest.status == Status.VERIFIED
    val evidence get() = visits.flatMap { it.photos }
}
@Serializable data class Job(
    val name: String, val client: String = "", val address: String = "",
    val id: String = uid(), val round: Int = 1, val archived: Boolean = false,
    val sample: Boolean = false, val rooms: List<String> = emptyList(),
    val trades: List<String> = emptyList(), val issues: List<Issue> = emptyList(),
    val lastRoom: String = "", val lastTrade: String = ""
) {
    val queue get() = issues.filterNot { it.verified }
    val photos get() = issues.flatMap { it.evidence }
    fun delta(trade: String, since: Int) = issues.filter { it.trade == trade && it.latest.number > since }
    fun replace(issue: Issue) = copy(issues = issues.map { if (it.number == issue.number) issue else it })
    fun basic(number: Int, status: Status): Job {
        require(!archived)
        val item = issues.first { it.number == number }
        if (item.latest.status == status) return this
        return replace(item.copy(visits = item.visits + Visit(round, status = status)))
    }
}

@Serializable data class Draft(
    val number: Int, val room: String, val trade: String, val title: String = "",
    val note: String = "", val photos: List<Photo> = emptyList(),
    val followUp: Boolean = false, val pending: Photo? = null,
    val newJob: Boolean = false
) {
    fun attach(photo: Photo): Draft {
        require(photos.size < 8 && photos.none { it.id == photo.id })
        return copy(photos = photos + photo, pending = null)
    }
}

@Serializable data class Ledger(
    val jobs: List<Job>, val selected: String = jobs.first().id,
    val draft: Draft? = null, val previewUsed: Boolean = false,
    val presetRooms: List<String> = emptyList(), val presetTrades: List<String> = emptyList(),
    val paper: Paper = Paper.LETTER, val language: String = ""
) {
    val job get() = jobs.first { it.id == selected }
    val active get() = jobs.filter { !it.archived && !it.sample }
    fun writable(pro: Boolean) = !job.archived && (job.sample || pro || job == active.firstOrNull())
    fun canStart(pro: Boolean) = pro || active.isEmpty()
    fun canCompare(pro: Boolean) = job.sample || pro || !previewUsed
    fun activate(id: String, pro: Boolean): Ledger {
        val target = jobs.first { it.id == id }
        require(target.archived && canStart(pro))
        return update(target.copy(archived = false))
    }
    fun select(id: String): Ledger {
        require(draft == null && jobs.any { it.id == id })
        return copy(selected = id)
    }
    fun add(next: Job, pro: Boolean): Ledger {
        require(draft == null && (canStart(pro) || next.archived))
        return copy(jobs = jobs + next, selected = next.id)
    }
    fun update(next: Job) = copy(jobs = jobs.map { if (it.id == next.id) next else it })
    fun firstCapture(next: Job, pro: Boolean): Ledger {
        require(job.sample && !next.sample && !next.archived && next.issues.isEmpty())
        val opened = add(next, pro).begin()
        return opened.copy(draft = opened.draft!!.copy(newJob = true))
    }
    fun discard(): Ledger {
        if (draft?.newJob != true) return copy(draft = null)
        require(job.issues.isEmpty())
        return copy(jobs = jobs.filterNot { it.id == selected }, selected = jobs.first { it.sample }.id, draft = null)
    }
    fun begin(issueNumber: Int? = null, followUp: Boolean = false): Ledger {
        require(draft == null && !job.archived)
        require(!followUp || issueNumber != null)
        val item = issueNumber?.let { number -> job.issues.first { it.number == number } }
        val base = item?.visits?.first()
        require(item == null || followUp || (item.visits.size == 1 && base!!.number == job.round))
        return copy(draft = Draft(
            item?.number ?: ((job.issues.maxOfOrNull { it.number } ?: 0) + 1),
            item?.room ?: job.lastRoom.ifEmpty { job.rooms.firstOrNull().orEmpty() },
            item?.trade ?: job.lastTrade.ifEmpty { job.trades.firstOrNull().orEmpty() },
            item?.title.orEmpty(), if (followUp) "" else base?.note.orEmpty(),
            if (followUp) emptyList() else base?.photos.orEmpty(), followUp
        ))
    }
    fun verify(issueNumber: Int, pro: Boolean): Ledger {
        if (job.issues.first { it.number == issueNumber }.verified) return this
        return begin(issueNumber, followUp = true).save(pro, Status.VERIFIED)
    }

    fun save(pro: Boolean, status: Status = Status.OPEN): Ledger {
        val d = requireNotNull(draft)
        require(writable(pro) && d.pending == null && d.photos.size <= 8)
        require(job.name.isNotBlank())
        require(d.room.isNotBlank() && d.trade.isNotBlank() && d.title.isNotBlank())
        val old = job.issues.find { it.number == d.number }
        val next = if (d.followUp) {
            require(canCompare(pro) && old != null && !old.verified && status != Status.OPEN)
            val n = maxOf(job.round, old.latest.number + 1)
            val visit = Visit(n, status = status, note = d.note, photos = d.photos)
            job.replace(old.copy(visits = old.visits + visit)).copy(round = n)
        } else {
            require(old == null || (old.visits.size == 1 && old.latest.number == job.round))
            val visit = Visit(job.round, old?.latest?.time ?: utc(), note = d.note, photos = d.photos)
            val item = Issue(d.number, d.title.trim(), d.room, d.trade, listOf(visit))
            val changed = if (old == null) job.copy(issues = job.issues + item) else job.replace(item)
            changed.copy(rooms = (job.rooms + d.room).distinct(), trades = (job.trades + d.trade).distinct(),
                lastRoom = d.room, lastTrade = d.trade)
        }
        return update(next).copy(draft = null,
            previewUsed = previewUsed || (d.followUp && !job.sample && !pro))
    }
}
