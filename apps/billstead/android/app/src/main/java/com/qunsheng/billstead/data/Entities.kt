package com.qunsheng.billstead.data

import androidx.room.*
import com.qunsheng.billstead.model.*
import java.time.LocalDate
import java.util.UUID
import kotlinx.serialization.Serializable

fun uid(): String = UUID.randomUUID().toString()

// Store editable decimals as text so a draft even preserves a trailing decimal point.
@Serializable
@Entity(tableName = "documents", indices = [Index(value = ["number"], unique = true)])
data class Document(
    @PrimaryKey val id: String = uid(),
    val number: String,
    val kind: Kind = Kind.INVOICE,
    val client: String = "",
    val address: String = "",
    val issued: String = LocalDate.now().toString(),
    val due: String = LocalDate.now().plusDays(14).toString(),
    val currency: String = "USD",
    val rate: String = "0",
    val taxMode: TaxMode = TaxMode.EXCLUSIVE,
    val discount: String = "0",
    val discountKind: DiscountKind = DiscountKind.PERCENT,
    val notes: String = "",
    val signature: String = "",
    val paper: PaperSize = PaperSize.A4,
    val source: String = "",
    val converted: Boolean = false,
    val draft: Boolean = true
)

@Serializable
@Entity(tableName = "line_items", primaryKeys = ["doc", "position"])
data class Line(val doc: String, val position: Int, val description: String = "",
                val quantity: String = "1", val price: String = "", val unit: String = "")

@Serializable
@Entity(tableName = "payments", indices = [Index("doc")])
data class Payment(@PrimaryKey val id: String = uid(), val doc: String, val amount: String,
                   val date: String = LocalDate.now().toString())

@Serializable
@Entity(tableName = "clients")
data class Client(@PrimaryKey val id: String = uid(), val name: String, val address: String = "")

@Serializable
@Entity(tableName = "catalog_items")
data class Item(@PrimaryKey val id: String = uid(), val name: String, val price: String, val unit: String = "")

@Serializable
@Entity(tableName = "business_profile")
data class Profile(@PrimaryKey val id: Int = 1, val name: String = "", val address: String = "",
                   val logo: String = "", val currency: String = "USD", val rate: String = "0",
                   val prefix: String = "INV", val paper: PaperSize = PaperSize.A4, val sequence: Int = 0,
                   val estimateSequence: Int = 0, val receiptSequence: Int = 0)

@Entity(tableName = "archives", primaryKeys = ["doc", "part"])
data class Archive(val doc: String, val part: Int, val bytes: ByteArray)
