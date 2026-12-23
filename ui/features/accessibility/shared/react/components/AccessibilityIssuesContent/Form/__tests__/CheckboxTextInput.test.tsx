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

import {render, screen, fireEvent, waitFor} from '@testing-library/react'
import CheckboxTextInput, {
  ALT_TEXT_REQUIRED_MESSAGE,
  altTextMaxLengthMessage,
} from '../CheckboxTextInput'
import {FormType, IssueWorkflowState} from '../../../../types'

beforeEach(() => {
  vi.resetAllMocks()
})

describe('CheckboxTextInput', () => {
  const defaultProps = {
    issue: {
      id: 'test-id',
      ruleId: 'test-rule',
      message: 'Test message',
      why: 'Test why',
      element: 'test-element',
      displayName: 'Test Display Name',
      path: 'test-path',
      workflowState: IssueWorkflowState.Active,
      form: {
        type: FormType.CheckboxTextInput,
        checkboxLabel: 'Test Checkbox Label',
        checkboxSubtext: 'Test checkbox subtext',
        label: 'Test TextArea Label',
        inputDescription: 'Test input description',
        inputMaxLength: 100,
      },
    },
    value: '',
    onChangeValue: vi.fn(),
    onValidationChange: vi.fn(),
  }

  it('renders without crashing', () => {
    render(<CheckboxTextInput {...defaultProps} />)
    expect(screen.getByTestId('checkbox-text-input-form')).toBeInTheDocument()
  })

  it('displays all text elements correctly', () => {
    render(<CheckboxTextInput {...defaultProps} />)

    expect(screen.getByText('Test Checkbox Label')).toBeInTheDocument()
    expect(screen.getByText('Test checkbox subtext')).toBeInTheDocument()
    expect(screen.getByText('Test TextArea Label')).toBeInTheDocument()
    expect(screen.getByText('Test input description')).toBeInTheDocument()
  })

  it('toggles checkbox and disables/enables textarea accordingly', () => {
    render(<CheckboxTextInput {...defaultProps} />)
    const checkbox = screen.getByRole('checkbox', {
      name: 'Test Checkbox Label Test checkbox subtext',
    })
    const textarea = screen.getByTestId('checkbox-text-input-form')

    expect(checkbox).not.toBeChecked()
    expect(textarea).toBeEnabled()

    fireEvent.click(checkbox)
    expect(checkbox).toBeChecked()
    expect(textarea).toBeDisabled()

    fireEvent.click(checkbox)
    expect(checkbox).not.toBeChecked()
    expect(textarea).toBeEnabled()
  })

  it('clears textarea value when checkbox is checked', () => {
    const propsWithValue = {
      ...defaultProps,
      value: 'test value',
    }
    render(<CheckboxTextInput {...propsWithValue} />)
    const checkbox = screen.getByRole('checkbox', {
      name: 'Test Checkbox Label Test checkbox subtext',
    })

    fireEvent.click(checkbox)
    expect(defaultProps.onChangeValue).toHaveBeenCalledWith('')
  })

  it('displays the provided value in textarea', () => {
    const propsWithValue = {
      ...defaultProps,
      value: 'test value',
    }
    render(<CheckboxTextInput {...propsWithValue} />)
    const textarea = screen.getByTestId('checkbox-text-input-form')
    expect(textarea).toHaveValue('test value')
  })

  describe('onValidationChange callback', () => {
    it('calls onValidationChange when user types valid text', async () => {
      const onValidationChange = vi.fn()
      const onChangeValue = vi.fn()

      const {rerender} = render(
        <CheckboxTextInput
          {...defaultProps}
          onValidationChange={onValidationChange}
          onChangeValue={onChangeValue}
        />,
      )

      onValidationChange.mockClear()

      const textarea = screen.getByTestId('checkbox-text-input-form')
      fireEvent.change(textarea, {target: {value: 'Valid alt text'}})

      rerender(
        <CheckboxTextInput
          {...defaultProps}
          value="Valid alt text"
          onValidationChange={onValidationChange}
          onChangeValue={onChangeValue}
        />,
      )

      await waitFor(() => {
        expect(onValidationChange).toHaveBeenCalledWith(true, undefined)
      })
    })

    it('calls onValidationChange when text exceeds max length', async () => {
      const onValidationChange = vi.fn()
      const onChangeValue = vi.fn()

      const {rerender} = render(
        <CheckboxTextInput
          {...defaultProps}
          onValidationChange={onValidationChange}
          onChangeValue={onChangeValue}
        />,
      )

      onValidationChange.mockClear()

      const longText = 'a'.repeat(150)
      const textarea = screen.getByTestId('checkbox-text-input-form')
      fireEvent.change(textarea, {target: {value: longText}})

      rerender(
        <CheckboxTextInput
          {...defaultProps}
          value={longText}
          onValidationChange={onValidationChange}
          onChangeValue={onChangeValue}
        />,
      )

      await waitFor(() => {
        expect(onValidationChange).toHaveBeenCalledWith(false, altTextMaxLengthMessage(100))
      })
    })

    it('calls onValidationChange when checkbox is checked (decorative image)', async () => {
      const onValidationChange = vi.fn()

      render(<CheckboxTextInput {...defaultProps} onValidationChange={onValidationChange} />)

      onValidationChange.mockClear()

      const checkbox = screen.getByRole('checkbox', {
        name: 'Test Checkbox Label Test checkbox subtext',
      })
      fireEvent.click(checkbox)

      expect(onValidationChange).toHaveBeenCalledWith(true, undefined)
    })

    it('does not call onValidationChange on initial render', () => {
      render(<CheckboxTextInput {...defaultProps} />)

      expect(defaultProps.onValidationChange).not.toHaveBeenCalled()
    })

    it('calls onValidationChange with invalid when user types only whitespace', () => {
      render(<CheckboxTextInput {...defaultProps} />)

      const textarea = screen.getByTestId('checkbox-text-input-form')
      fireEvent.change(textarea, {target: {value: '   '}})

      expect(defaultProps.onValidationChange).toHaveBeenCalledWith(false, ALT_TEXT_REQUIRED_MESSAGE)
    })
  })

  describe('isDisabled prop', () => {
    it('disables textarea when isDisabled is true', () => {
      render(<CheckboxTextInput {...defaultProps} isDisabled={true} />)

      const textarea = screen.getByTestId('checkbox-text-input-form')
      expect(textarea).toBeDisabled()
    })


  })
})
