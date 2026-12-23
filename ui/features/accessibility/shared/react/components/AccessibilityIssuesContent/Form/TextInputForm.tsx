/*
 * Copyright (C) 2025 - present Instructure, Inc.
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
import React, {forwardRef, useImperativeHandle, useRef} from 'react'
import {TextInput} from '@instructure/ui-text-input'
import {useScope as createI18nScope} from '@canvas/i18n'
import {FormComponentProps, FormComponentHandle} from './index'

const I18n = createI18nScope('accessibility_checker')

export const CAPTION_EMPTY_MESSAGE = I18n.t('Caption cannot be empty.')

const TextInputForm: React.FC<FormComponentProps & React.RefAttributes<FormComponentHandle>> =
  forwardRef<FormComponentHandle, FormComponentProps>(
    (
      {
        issue,
        error,
        value,
        onValidationChange,
        onChangeValue,
        isDisabled,
      }: FormComponentProps,
      ref,
    ) => {
      const inputRef = useRef<HTMLInputElement | null>(null)

      useImperativeHandle(ref, () => ({
        focus: () => {
          inputRef.current?.focus()
        },
      }))

      const handleOnChange = (value: string) => {
        onChangeValue(value)

        if (value?.trim().length === 0) {
          onValidationChange?.(false, CAPTION_EMPTY_MESSAGE)
        } else {
          onValidationChange?.(true)
        }
      }


      return (
        <TextInput
          data-testid="text-input-form"
          renderLabel={issue.form.label}
          value={value || ''}
          onChange={(_, value) => handleOnChange(value)}
          inputRef={el => (inputRef.current = el)}
          isRequired
          messages={error ? [{text: error, type: 'newError' as const}] : []}
          interaction={isDisabled ? 'disabled' : 'enabled'}
        />
      )
    },
  )

export default TextInputForm
