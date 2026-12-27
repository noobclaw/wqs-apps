package com.qunsheng.formdock

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Transaction
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

private val draftJson = Json { encodeDefaults = true }

// A single SQLite row is the complete atomic revision of a draft, including embedded ink.
// BLOB avoids SQLite text conversions. Query it in chunks to stay below CursorWindow limits.
@Entity data class Document(@PrimaryKey val hash: String, val name: String, val pages: Int,
                            val cert: Boolean, val modified: Long, val data: ByteArray)
@Entity data class Library(@PrimaryKey val id: Int = 1, val data: ByteArray)
@Entity data class Receipt(@PrimaryKey val hash: String)
data class Header(val hash: String, val name: String, val pages: Int, val cert: Boolean, val modified: Long)

@Dao abstract class Store {
    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract fun write(doc: Document)
    @Query("DELETE FROM Document WHERE hash=:hash") abstract fun deleteDocument(hash: String)
    @Query("SELECT EXISTS(SELECT 1 FROM Library WHERE id=1)") abstract fun hasVault(): Boolean
    @Insert(onConflict = OnConflictStrategy.REPLACE) abstract fun writeVault(row: Library)
    @Insert(onConflict = OnConflictStrategy.IGNORE) abstract fun record(row: Receipt): Long
    @Query("SELECT hash FROM Receipt") abstract fun receipts(): List<String>
    @Query("SELECT hash,name,pages,cert,modified FROM Document ORDER BY modified DESC")
    abstract fun headers(): List<Header>
    @Query("SELECT substr(data,:start,524288) FROM Document WHERE hash=:hash")
    abstract fun chunk(hash: String, start: Int): ByteArray
    @Query("SELECT substr(data,:start,524288) FROM Library WHERE id=1")
    abstract fun vaultChunk(start: Int): ByteArray?

    private fun read(next: (Int) -> ByteArray?): String {
        val bytes = java.io.ByteArrayOutputStream()
        while (true) {
            val part = next(bytes.size() + 1) ?: break
            bytes.write(part)
            if (part.size < 524288) break
        }
        return bytes.toString("UTF-8")
    }

    @Transaction open fun load(): List<Draft> = headers().map { h ->
        Draft(h.hash, h.name, h.pages, h.cert, draftJson.decodeFromString<List<Field>>(
            read { chunk(h.hash, it) }), h.modified)
    }
    fun save(d: Draft) = write(Document(d.hash, d.name, d.pages, d.hasDigitalSignature,
        d.modified, draftJson.encodeToString(d.fields).encodeToByteArray()))

    @Transaction open fun vault(): Vault = read(::vaultChunk).let {
        if (it.isEmpty()) Vault(1, emptyList(), emptyList()) else Vault.decode(it)
    }
    @Transaction open fun loadOrSeedVault(personal: String): Vault {
        if (hasVault()) return vault()
        return restore(Vault(1, listOf(Profile(personal, emptyMap())), emptyList()).encode())
    }
    @Transaction open fun restore(raw: String): Vault {
        val candidate = Vault.decode(raw)
        writeVault(Library(data = candidate.encode().encodeToByteArray()))
        return candidate
    }
}

@Database(entities = [Document::class, Library::class, Receipt::class], version = 1, exportSchema = false)
abstract class FormDatabase : RoomDatabase() {
    abstract fun store(): Store
    companion object {
        fun open(context: Context) = Room.databaseBuilder(context, FormDatabase::class.java, "forms.db").build()
    }
}
