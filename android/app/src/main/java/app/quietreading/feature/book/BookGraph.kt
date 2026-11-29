package app.quietreading.feature.book

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavType
import androidx.navigation.compose.composable
import androidx.navigation.navArgument
import app.quietreading.app.AppNav
import app.quietreading.app.Routes
import app.quietreading.data.Book
import app.quietreading.data.ReadingStatus
import app.quietreading.feature.progress.FinishedScreen
import app.quietreading.feature.progress.UpdatePageScreen
import app.quietreading.feature.progress.WhatNextScreen

/** Routes of book details and its flows (update page, Finished moment, What's next, note). */
object BookRoutes {
    const val UPDATE = "book/{id}/update?minutes={minutes}"
    const val FINISH = "book/{id}/finish"
    const val NOTE = "book/{id}/note?edit={edit}"
    const val WHAT_NEXT = "whatnext"
    const val EDIT = "book/{id}/edit"
    fun edit(id: Long) = "book/$id/edit"
    fun update(id: Long, minutes: Int? = null) = "book/$id/update" + (minutes?.let { "?minutes=$it" } ?: "")
    fun finish(id: Long) = "book/$id/finish"
    fun note(id: Long, edit: Long? = null) = "book/$id/note" + (edit?.let { "?edit=$it" } ?: "")
}

private val idArg = listOf(navArgument("id") { type = NavType.LongType })

fun NavGraphBuilder.bookGraph(nav: AppNav) {
    composable(Routes.BOOK, arguments = idArg) { e ->
        WithBook(e.arguments?.getLong("id"), nav) { BookDetailScreen(it, nav) }
    }
    composable(BookRoutes.UPDATE, arguments = idArg + navArgument("minutes") { type = NavType.IntType; defaultValue = -1 }) { e ->
        val minutes = e.arguments?.getInt("minutes")?.takeIf { it > 0 }
        WithBook(e.arguments?.getLong("id"), nav) { book ->
            UpdatePageScreen(book, timerMinutes = minutes, onClose = nav::back, onFinish = {
                nav.controller.navigate(BookRoutes.finish(book.id)) { popUpTo(BookRoutes.UPDATE) { inclusive = true } }
            })
        }
    }
    composable(BookRoutes.FINISH, arguments = idArg) { e ->
        val books = rememberAllBooks()
        WithBook(e.arguments?.getLong("id"), nav) { book ->
            FinishedScreen(book, books.orEmpty().filter { it.status == ReadingStatus.ToRead }) { hasNext ->
                if (hasNext) nav.controller.navigate(BookRoutes.WHAT_NEXT) { popUpTo(BookRoutes.FINISH) { inclusive = true } }
                else nav.back()
            }
        }
    }
    composable(BookRoutes.NOTE, arguments = idArg + navArgument("edit") { type = NavType.LongType; defaultValue = -1L }) { e ->
        val edit = e.arguments?.getLong("edit")?.takeIf { it > 0 }
        WithBook(e.arguments?.getLong("id"), nav) { book ->
            NoteComposerScreen(book, onClose = nav::back, editing = edit?.let { id -> book.sessions.firstOrNull { it.id == id } })
        }
    }
    composable(BookRoutes.EDIT, arguments = idArg) { e ->
        WithBook(e.arguments?.getLong("id"), nav) { EditBookScreen(it, onClose = nav::back) }
    }
    composable(BookRoutes.WHAT_NEXT) {
        val books = rememberAllBooks() ?: return@composable
        WhatNextScreen(books.filter { it.status == ReadingStatus.ToRead }, onDone = nav::back)
    }
}

/** Finds the book by id; if it was removed, goes back. */
@Composable
private fun WithBook(id: Long?, nav: AppNav, content: @Composable (Book) -> Unit) {
    val books = rememberAllBooks() ?: return
    val book = books.firstOrNull { it.id == id }
    if (book == null) {
        LaunchedEffect(Unit) { nav.back() }
        return
    }
    content(book)
}
