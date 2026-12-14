package cn.crid.next.ui

import android.os.Bundle
import android.os.Parcel
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.SavedStateViewModelFactory
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.savedstate.SavedStateRegistry
import androidx.savedstate.SavedStateRegistryController
import androidx.savedstate.SavedStateRegistryOwner
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.core.Course
import cn.crid.next.core.CourseEditTarget
import cn.crid.next.core.Lesson
import cn.crid.next.core.Period
import cn.crid.next.core.Semester
import org.junit.Assert.*
import org.junit.Test

/** Round-trip the activity's saved state through a parcel and create a genuinely new ViewModelStore. */
class EditorStateInstrumentedTest {
    private class Host(previous: Bundle? = null) : SavedStateRegistryOwner, ViewModelStoreOwner {
        override val lifecycle = LifecycleRegistry(this)
        override val viewModelStore = ViewModelStore()
        private val controller = SavedStateRegistryController.create(this)
        override val savedStateRegistry: SavedStateRegistry get() = controller.savedStateRegistry
        init {
            controller.performAttach()
            controller.performRestore(previous)
            lifecycle.currentState = Lifecycle.State.CREATED
        }
        val editor = ViewModelProvider(viewModelStore, SavedStateViewModelFactory(null, this))[EditorDraftViewModel::class.java]

        fun recreate(): Host {
            val parcel = Parcel.obtain()
            val state = Bundle()
            controller.performSave(state)
            lifecycle.currentState = Lifecycle.State.DESTROYED
            viewModelStore.clear()
            return try {
                parcel.writeBundle(state)
                assertTrue("A large routine timetable should have a compact saved state", parcel.dataSize() < 128 * 1_024)
                parcel.setDataPosition(0)
                Host(parcel.readBundle(javaClass.classLoader))
            } finally { parcel.recycle() }
        }
    }

    @Test fun aFreshOwnerRestoresTheLastInputAndForgetsDiscardedDrafts() =
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val term = Semester("s", "Autumn", "2026-09-07", "2026-12-27", 16, listOf(Period(1, "08:00", "08:45")))
            for (count in listOf(1, 240)) {
                val course = Course("course", "Algebra", lessons = List(count) { index ->
                    Lesson((1..16).toList(), index % 7 + 1, 1, 1, location = "Room $index",
                        teacher = "Teacher $index", note = "Reading list ".repeat(40))
                })
                val target = CourseEditTarget("p", "s", listOf(course))
                val first = Host()
                first.editor.prepare("editing", target, term, null)
                val id = requireNotNull(first.editor.draft).lessons.last().rowId
                first.editor.editLesson(id) { it.copy(weeks = listOf(2, 3), teacher = "New teacher") }
                first.editor.edit { it.copy(name = "Final character · 末") }
                val draft = first.editor.draft
                val second = first.recreate()
                assertNotSame(first.editor, second.editor)
                assertEquals(target, second.editor.target)
                assertEquals(draft, second.editor.draft)
                assertTrue(second.editor.dirty)
                second.editor.clear()
                val last = second.recreate()
                assertNull(last.editor.draft)
                last.viewModelStore.clear()
            }
        }
}
