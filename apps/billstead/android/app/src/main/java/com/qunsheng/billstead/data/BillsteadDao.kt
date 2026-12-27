package com.qunsheng.billstead.data

import androidx.room.*

@Dao
interface BillsteadDao {
    @Query("SELECT * FROM documents ORDER BY rowid DESC") fun documents(): List<Document>
    @Query("SELECT * FROM line_items WHERE doc = :id ORDER BY position") fun linesFor(id: String): List<Line>
    @Query("UPDATE documents SET draft = 0 WHERE id = :id") fun issue(id: String)
    @Query("SELECT * FROM line_items ORDER BY position") fun lines(): List<Line>
    @Query("SELECT * FROM payments ORDER BY rowid") fun payments(): List<Payment>
    @Query("SELECT * FROM clients ORDER BY rowid") fun clients(): List<Client>
    @Query("SELECT * FROM catalog_items ORDER BY rowid") fun items(): List<Item>
    @Query("SELECT * FROM business_profile LIMIT 1") fun profile(): Profile?

    @Insert(onConflict = OnConflictStrategy.REPLACE) fun put(doc: Document)
    @Insert fun lines(rows: List<Line>)
    @Insert fun payments(rows: List<Payment>)
    @Insert fun clients(rows: List<Client>)
    @Insert fun items(rows: List<Item>)
    @Insert(onConflict = OnConflictStrategy.REPLACE) fun put(profile: Profile)
    @Query("DELETE FROM documents WHERE id = :id") fun remove(id: String)
    @Query("DELETE FROM line_items WHERE doc = :id") fun removeLines(id: String)
    @Query("DELETE FROM payments WHERE doc = :id") fun removePayments(id: String)
    @Query("DELETE FROM clients") fun clearClients()
    @Query("DELETE FROM catalog_items") fun clearItems()
    @Query("DELETE FROM archives WHERE doc = :id") fun clearArchive(id: String)
    @Insert fun archive(row: Archive)
    @Query("SELECT * FROM archives WHERE doc = :id ORDER BY part") fun archive(id: String): List<Archive>
}
