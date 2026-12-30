package com.qunsheng.rechecklog

import com.android.billingclient.api.Purchase
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.time.Instant

class LedgerTest {
    private val photo = Photo()
    private val issue = Issue(1, "Outlet", "Kitchen", "Electrical", listOf(Visit(1, photos = listOf(photo))))
    private val job = Job("Oakridge", issues = listOf(issue))
    private val state = Ledger(listOf(job))

    @Test fun tcCap01FirstDraftReservesSlotOnlyUntilDiscard() {
        val initial = Ledger(listOf(Job("Sample", sample = true)))
        val draft = initial.firstCapture(Job("", trades = listOf("Electrical")), false)
        assertTrue(draft.draft!!.newJob)
        assertFalse(draft.job.sample)
        assertFalse(draft.canStart(false))
        assertEquals(initial, draft.discard())
        val populated = draft.update(draft.job.copy(name = "Site")).copy(
            draft = draft.draft!!.copy(room = "Kitchen", title = "Outlet"))
        val saved = populated.save(false)
        assertEquals("Site", saved.job.name)
        assertEquals("Electrical", saved.job.issues.single().trade)
        assertNull(saved.draft)
        assertFalse(saved.previewUsed)
    }

    @Test fun tcCap02CarryForwardAndOverride() {
        val start = Ledger(listOf(Job("Site"))).begin()
        val saved = start.copy(draft = Draft(1, "Kitchen", "Electrical", "Outlet")).save(false)
        val draft = saved.begin().draft!!
        assertEquals("Kitchen", draft.room)
        assertEquals("Electrical", draft.trade)
        val changed = saved.copy(draft = draft.copy(title = "Leak", trade = "Plumbing")).save(false)
        assertEquals("Plumbing", changed.begin().draft!!.trade)
        assertEquals(2, changed.job.issues.size)
    }

    @Test fun tcRec01ReopenPreservesEvidence() {
        val follow = Photo()
        val start = state.begin(issue.number, true)
        val saved = start.copy(draft = start.draft!!.attach(follow).copy(note = "Still loose"))
            .save(false, Status.REOPENED)
        val item = saved.job.queue.single()
        assertEquals(2, saved.job.round)
        assertEquals(issue.latest, item.visits.first())
        assertEquals(listOf(photo, follow), item.evidence)
        assertEquals("Still loose", item.latest.note)
        assertEquals(Status.REOPENED, item.latest.status)
        assertFalse(saved.canCompare(false))
        assertThrows(IllegalArgumentException::class.java) { saved.begin(item.number, true).save(false, Status.VERIFIED) }
        assertThrows(IllegalArgumentException::class.java) { saved.begin(item.number) }
    }

    @Test fun tcRec02UtcAndCounts() {
        val before = Instant.now()
        val saved = state.verify(issue.number, true).job
        val item = saved.issues.single()
        assertFalse(Instant.parse(item.latest.time).isBefore(before))
        assertTrue(item.verified)
        assertTrue(saved.queue.isEmpty())
        assertEquals(1, saved.issues.count { it.room == "Kitchen" && it.trade == "Electrical" && it.verified })
        assertEquals(1, saved.basic(1, Status.REOPENED).queue.size)
    }

    @Test fun repeatedVerificationIsIdempotentEvenAfterUsingFreePreview() {
        val verified = state.verify(issue.number, false)
        assertTrue(verified.previewUsed)
        assertSame(verified, verified.verify(issue.number, false))
        assertSame(verified.job, verified.job.basic(issue.number, Status.VERIFIED))
        assertEquals(2, verified.job.issues.single().visits.size)
    }

    @Test fun tcPdf02TradeAndVisitIntersection() {
        val unchanged = issue.copy(number = 2)
        val other = issue.copy(number = 3, trade = "Paint", visits = listOf(Visit(2)))
        val created = issue.copy(number = 4, visits = listOf(Visit(2)))
        val job2 = job.copy(round = 2, issues = listOf(issue, unchanged, other, created)).basic(1, Status.REOPENED)
        assertEquals(listOf(1, 4), job2.delta("Electrical", 1).map { it.number })
        assertTrue(job2.delta("Electrical", 2).isEmpty())
        assertEquals(1, job2.delta("Paint", 1).size)
    }

    @Test fun tcIap01NoFallbackPrice() {
        val path = listOf(File("src/main/java"), File("app/src/main/java")).first { it.isDirectory }
        assertTrue(path.isDirectory)
        assertTrue(path.walk().filter { it.extension == "kt" }.none { Regex("""\x24\d+[.,]\d{2}""").containsMatchIn(it.readText()) })
        assertTrue(path.walk().filter { it.extension == "kt" }.any { "formattedPrice" in it.readText() })
    }

    @Test fun tcIap02And03OnlyCurrentConfirmedAnnualGrantsAccess() {
        val paid = Access(listOf("com.qunsheng.rechecklog.pro_yearly"), Purchase.PurchaseState.PURCHASED, true)
        assertTrue(paid.isPro)
        assertFalse(paid.copy(state = Purchase.PurchaseState.PENDING).isPro)
        assertFalse(paid.copy(state = Purchase.PurchaseState.UNSPECIFIED_STATE).isPro)
        assertFalse(paid.copy(products = listOf("other")).isPro)
        val unconfirmed = paid.copy(acknowledged = false)
        assertTrue(unconfirmed.needsAck)
        assertFalse(unconfirmed.isPro)
        assertTrue(grantsPro(listOf(paid)))
        assertFalse(grantsPro(emptyList()))
        assertFalse(grantsPro(listOf(unconfirmed, paid.copy(products = listOf("unrelated")))))
    }

    @Test fun tcIap04FreeSlotAndPreview() {
        val demo = Ledger(listOf(Job("Example", sample = true)))
        assertTrue(demo.canStart(false))
        assertFalse(state.canStart(false))
        assertTrue(state.canStart(true))
        assertTrue(state.update(job.copy(archived = true)).canStart(false))
        assertThrows(IllegalArgumentException::class.java) { state.add(Job("Other"), false) }
        val archived = state.update(job.copy(archived = true))
        assertFalse(archived.activate(job.id, false).canStart(false))
        val second = archived.add(Job("Second"), false)
        assertThrows(IllegalArgumentException::class.java) { second.activate(job.id, false) }
        assertTrue(state.canCompare(false))
        assertFalse(state.copy(previewUsed = true).canCompare(false))
    }

    @Test fun tcIap05LapsePreservesHistoricalEvidence() {
        val paid = state.add(job.copy(id = uid()), true)
        assertFalse(paid.writable(false))
        paid.jobs.forEach {
            val readable = paid.select(it.id)
            assertEquals(listOf(photo), readable.job.photos)
            assertEquals(issue.visits, readable.job.issues.single().visits)
        }
    }
}
