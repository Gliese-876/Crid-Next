package cn.crid.next.platform

import cn.crid.next.core.AppState
import cn.crid.next.core.Occurrence
import java.security.MessageDigest

internal object ReminderIdentity {
    /** Formatting-only edits do not create another notification for an already delivered class. */
    fun deliveryId(state: AppState, occurrence: Occurrence): String {
        val course = occurrence.course
        val bytes = buildString {
            fun field(value: String) { append(value.length).append(':').append(value) }
            field(state.selectedSemesterId.orEmpty())
            field(state.selectedPlanId.orEmpty())
            // Preserve the byte sequence of delivered classes. An exam can be imported again
            // with a new row ID, so use its canonical identity in a separate field namespace.
            if (course.isExam) {
                field("exam")
                field(course.identityKey())
            } else field(course.id)
            field(occurrence.date.toString())
            field(occurrence.start.toString())
            field(occurrence.end.toString())
            field(occurrence.lesson.location.filterNot(Char::isWhitespace))
            field(occurrence.lesson.teacher.filterNot(Char::isWhitespace))
        }.toByteArray(Charsets.UTF_8)
        val hash = MessageDigest.getInstance("SHA-256").digest(bytes).toHexString()
        // The local class date/time stays stable if the phone's time zone changes after delivery.
        return "${occurrence.date}:$hash"
    }
}
