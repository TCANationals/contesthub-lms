/*
 * Copyright (C) 2015 - present Instructure, Inc.
 *
 * This file is part of Canvas.
 *
 * Canvas is free software: you can redistribute it and/or modify it under
 * the terms of the GNU Affero General Public License as published by the Free
 * Software Foundation, version 3 of the License.
 *
 * Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
 * A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
 * details.
 *
 * You should have received a copy of the GNU Affero General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

import {getDirection} from '@canvas/i18n/rtlHelper'

export default function defaultConfig() {
  return {
    body_class:
      (window.ENV.FEATURES?.canvas_k6_theme ||
        window.ENV.K5_SUBJECT_COURSE ||
        window.ENV.K5_HOMEROOM_COURSE) &&
      !window.ENV.USE_CLASSIC_FONT
        ? 'elementary-theme'
        : 'default-theme',
    directionality: getDirection(),
    // Keep the equation editor available even when RCS is unavailable.
    plugins: ['instructure_equation'],
    content_css: window.ENV.url_to_what_gets_loaded_inside_the_tinymce_editor_css,
    init_instance_callback: (ed: {id: string}) => {
      const parent = document.getElementById(`tinymce-parent-of-${ed.id}`)
      if (parent) parent.style.visibility = 'visible'
    },
    show_media_upload: !!ENV.RICH_CONTENT_CAN_UPLOAD_FILES,
  }
}
