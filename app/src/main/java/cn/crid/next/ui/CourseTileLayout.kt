package cn.crid.next.ui

internal data class CourseTileLines(val title: Int, val location: Int, val teacher: Int)

/** Name and room share the available space before a teacher is added to the card. */
internal fun courseTileLines(
    titleLines: Int,
    locationLines: Int,
    teacherLines: Int,
    titleLineHeight: Float,
    detailLineHeight: Float,
    availableHeight: Float,
    spacing: Float = 3f,
): CourseTileLines {
    val name = titleLines.coerceAtLeast(1)
    val room = locationLines.coerceAtLeast(0)
    var titles = 1
    var rooms = minOf(room, 1)
    var remaining = availableHeight - titleLineHeight - rooms * (detailLineHeight + spacing)
    while (true) {
        val moreTitle = titles < name && remaining >= titleLineHeight
        if (moreTitle) {
            titles++
            remaining -= titleLineHeight
        }
        if (rooms < room && remaining >= detailLineHeight) {
            rooms++
            remaining -= detailLineHeight
        } else if (!moreTitle) break
    }
    var teachers = 0
    if (titles == name && rooms == room && remaining >= detailLineHeight + spacing) {
        remaining -= spacing
        while (teachers < teacherLines && remaining >= detailLineHeight) {
            teachers++
            remaining -= detailLineHeight
        }
    }
    return CourseTileLines(titles, rooms, teachers)
}
