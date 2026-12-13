package app.quietreading.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Delete
import androidx.room.Insert
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Transaction
import androidx.room.Update
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine

@Dao
interface BookDao {
    @Query("SELECT * FROM books") fun books(): Flow<List<BookEntity>>
    @Query("SELECT * FROM sessions") fun sessions(): Flow<List<SessionEntity>>
    @Query("SELECT * FROM quotes") fun quotes(): Flow<List<QuoteEntity>>
    @Query("SELECT * FROM books WHERE id = :id") suspend fun book(id: Long): BookEntity?
    @Query("SELECT * FROM books") suspend fun allBooks(): List<BookEntity>

    @Insert suspend fun insert(book: BookEntity): Long
    @Insert suspend fun insertAll(books: List<BookEntity>): List<Long>
    @Update suspend fun update(book: BookEntity)
    @Delete suspend fun delete(book: BookEntity)
    @Query("DELETE FROM books") suspend fun deleteAllBooks()

    @Insert suspend fun insert(session: SessionEntity): Long
    @Update suspend fun update(session: SessionEntity)
    @Delete suspend fun delete(session: SessionEntity)

    @Insert suspend fun insert(quote: QuoteEntity): Long
    @Update suspend fun update(quote: QuoteEntity)
    @Delete suspend fun delete(quote: QuoteEntity)

    @Transaction
    suspend fun addSession(book: BookEntity, session: SessionEntity) {
        insert(session)
        update(book)
    }
}

@Database(entities = [BookEntity::class, SessionEntity::class, QuoteEntity::class], version = 4, exportSchema = false)
abstract class AppDatabase : RoomDatabase() {
    abstract fun books(): BookDao

    companion object {
        @Volatile private var instance: AppDatabase? = null
        fun get(context: Context): AppDatabase = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(context.applicationContext, AppDatabase::class.java, "quiet-reading.db")
                .addMigrations(MIGRATION_1_2, MIGRATION_2_3, MIGRATION_3_4)
                .build().also { instance = it }
        }
    }
}

/** v2 (29 Nov 2026): format, language, work and series, same as iOS. */
private val MIGRATION_1_2 = object : Migration(1, 2) {
    override fun migrate(db: SupportSQLiteDatabase) {
        listOf("language TEXT", "format TEXT", "workKey TEXT", "seriesId TEXT", "seriesName TEXT", "seriesNumber REAL", "identityChecked INTEGER")
            .forEach { db.execSQL("ALTER TABLE books ADD COLUMN $it") }
    }
}

/** v3 (12 Dec 2026): the reader's own shelves, same as iOS `Book.shelves`. */
private val MIGRATION_2_3 = object : Migration(2, 3) {
    override fun migrate(db: SupportSQLiteDatabase) {
        db.execSQL("ALTER TABLE books ADD COLUMN shelves TEXT NOT NULL DEFAULT ''")
    }
}

/** v4 (13 Dec 2026): rereads, same as iOS `Book.previousReads` / `rereadStarted`. */
private val MIGRATION_3_4 = object : Migration(3, 4) {
    override fun migrate(db: SupportSQLiteDatabase) {
        db.execSQL("ALTER TABLE books ADD COLUMN previousReads TEXT NOT NULL DEFAULT ''")
        db.execSQL("ALTER TABLE books ADD COLUMN rereadStarted INTEGER")
    }
}

/** Every book with its sessions and quotes, kept up to date. */
fun BookDao.library(): Flow<List<Book>> = combine(books(), sessions(), quotes()) { books, sessions, quotes ->
    val s = sessions.groupBy { it.bookId }
    val q = quotes.groupBy { it.bookId }
    books.map { Book(it, s[it.id].orEmpty().sortedBy { x -> x.date }, q[it.id].orEmpty().sortedByDescending { x -> x.date }) }
}
