/*
 * Copyright (C) 2026 - present Instructure, Inc.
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

import 'mathlive/fonts.css'
import {MathfieldElement} from 'mathlive'

MathfieldElement.soundsDirectory = null

const style = document.createElement('style')
style.textContent = `
  /* Keep suggestions above the modal and use the RCE's own toolbar. */
  #mathlive-suggestion-popover,
  #mathlive-environment-popover {
    z-index: 20000 !important;
  }
  .rce-equation-editor math-field::part(virtual-keyboard-toggle),
  .rce-equation-editor math-field::part(menu-toggle) {
    display: none;
  }
`
document.head.appendChild(style)
