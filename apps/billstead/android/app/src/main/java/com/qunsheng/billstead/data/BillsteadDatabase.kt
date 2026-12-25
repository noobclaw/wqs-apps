package com.qunsheng.billstead.data

import android.content.Context
import androidx.room.*

@Database(entities = [Document::class, Line::class, Payment::class, Client::class,
    Item::class, Profile::class, Archive::class], version = 1, exportSchema = false)
abstract class BillsteadDatabase : RoomDatabase() {
    abstract fun dao(): BillsteadDao

    companion object {
        @Volatile private var instance: BillsteadDatabase? = null
        fun get(context: Context) = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(context.applicationContext,
                BillsteadDatabase::class.java, "billstead.db").build().also { instance = it }
        }
    }
}
