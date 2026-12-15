package cn.crid.next.ui

import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import cn.crid.next.R

/** Material Symbols Rounded. Navigation destinations use their filled variant when selected. */
@Composable
internal fun AppGlyph(
    id: String,
    tint: Color = MaterialTheme.colorScheme.onSurface,
    modifier: Modifier = Modifier.size(24.dp),
    filled: Boolean = false,
) {
    val resource = when (id) {
        "add" -> R.drawable.ms_add
        "more" -> R.drawable.ms_more_vert
        "expand" -> R.drawable.ms_expand_more
        "collapse" -> R.drawable.ms_expand_less
        "person", "author" -> R.drawable.ms_person
        "location" -> R.drawable.ms_location_on
        "course" -> R.drawable.ms_menu_book
        "exam" -> R.drawable.ms_edit_document
        "close" -> R.drawable.ms_close
        "check" -> R.drawable.ms_check
        "sync", "refresh" -> R.drawable.ms_refresh
        "info", "about" -> R.drawable.ms_info
        "back" -> R.drawable.ms_arrow_back
        "previous" -> R.drawable.ms_chevron_left
        "next" -> R.drawable.ms_chevron_right
        "import" -> R.drawable.ms_download
        "export" -> R.drawable.ms_upload
        "edit" -> R.drawable.ms_edit
        "delete" -> R.drawable.ms_delete
        "folder" -> R.drawable.ms_folder_open
        "open" -> R.drawable.ms_open_in_new
        "share", "origin" -> R.drawable.ms_share
        "calendar", "week" -> if (filled) R.drawable.ms_calendar_month_fill else R.drawable.ms_calendar_month
        "holiday" -> R.drawable.ms_event_busy
        "makeup" -> R.drawable.ms_event_upcoming
        "time", "pending" -> R.drawable.ms_schedule
        "sun", "today" -> if (filled) R.drawable.ms_light_mode_fill else R.drawable.ms_light_mode
        "moon" -> R.drawable.ms_dark_mode
        "system" -> R.drawable.ms_computer
        "language" -> R.drawable.ms_language
        "notification" -> R.drawable.ms_notifications
        "overlap" -> R.drawable.ms_layers
        "plans" -> if (filled) R.drawable.ms_view_agenda_fill else R.drawable.ms_view_agenda
        "copy" -> R.drawable.ms_content_copy
        "settings" -> if (filled) R.drawable.ms_settings_fill else R.drawable.ms_settings
        "palette" -> R.drawable.ms_palette
        "alarm" -> R.drawable.ms_alarm
        "code" -> R.drawable.ms_import_contacts
        "thanks" -> R.drawable.ms_school
        else -> R.drawable.ms_settings
    }
    Icon(painterResource(resource), contentDescription = null, tint = tint, modifier = modifier)
}
