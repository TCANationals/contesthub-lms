/*
 * Copyright (C) 2021 - present Instructure, Inc.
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

import React, {useEffect, useRef, useReducer} from 'react'
import type {Root} from 'react-dom/client'
import {render} from '@canvas/react'
import {useScope as createI18nScope} from '@canvas/i18n'
import {Modal} from '@instructure/ui-modal'
import {View} from '@instructure/ui-view'
import {Heading} from '@instructure/ui-heading'
import {Button, CloseButton} from '@instructure/ui-buttons'
import {Spinner} from '@instructure/ui-spinner'
import {showFlashError, showFlashSuccess} from '@canvas/alerts'
import {GroupContext, SPLIT, API_STATE, stateToContext} from './context'

import {GroupSetName} from './GroupSetName'
import {GroupStructure} from './GroupStructure'
import {AssignmentProgress} from './AssignmentProgress'
import doFetchApi from '@canvas/do-fetch-api-effect'
import {Responsive} from '@instructure/ui-responsive'

const I18n = createI18nScope('groups')

interface State {
  name: string
  bySection: boolean
  splitGroups: string
  createGroupCount: string
  createGroupMemberCount: string
  apiState: number
  errors: {
    name?: string
    structure?: string
  }
}

interface CreateOrEditSetModalProps {
  closed?: boolean
  onDismiss?: (result: any) => void
  studentSectionCount?: number
  context?: string
  contextId?: string
  mockApi?: typeof doFetchApi
}

type Action =
  | {ev: 'reset'}
  | {ev: 'error'; name?: string; structure?: string}
  | {ev: 'api-change'; to: string}
  | {ev: 'name-change'; to: string}
  | {
      ev: 'structure-change'
      to: {
        createGroupCount: string
        createGroupMemberCount: string
        splitGroups: string
        bySection: boolean
      }
    }

const INITIAL_STATE: State = Object.freeze({
  name: '',
  bySection: false,
  splitGroups: '0',
  createGroupCount: '0',
  createGroupMemberCount: '0',
  apiState: API_STATE.inactive,
  errors: {},
})

function reducer(prevState: State, action: Action): State {
  switch (action.ev) {
    case 'reset':
      return INITIAL_STATE
    case 'error': {
      const errors = {...prevState.errors}
      if (action.name) errors.name = action.name
      if (action.structure) errors.structure = action.structure
      return {...prevState, errors}
    }
    case 'api-change':
      return {...prevState, apiState: (API_STATE as any)[action.to]}
    case 'name-change': {
      const errors = {...prevState.errors}
      delete errors.name
      return {...prevState, errors, name: action.to}
    }
    case 'structure-change': {
      const errors = {...prevState.errors}
      delete errors.structure
      return {...prevState, ...action.to, errors}
    }
    default:
      throw new RangeError('bad event passed to dispatcher')
  }
}

const ASYNC_ACTIVE_STATES = ['queued', 'running']

const modalLabel = () => I18n.t('Create Group Set')

const Divider = () => (
  <View as="div" margin="medium none">
    <hr style={{border: 'none', borderBottom: '1px dotted #aaa'}} />
  </View>
)

export const CreateOrEditSetModal: React.FC<CreateOrEditSetModalProps> = ({
  closed = false,
  onDismiss = Function.prototype,
  studentSectionCount,
  context,
  contextId,
}) => {
  const [st, dispatch] = useReducer(reducer, INITIAL_STATE)
  const topElement = useRef<HTMLElement | null>(null)
  const creationJSON = useRef<any>(undefined)
  const areErrors = Object.keys(st.errors).length > 0
  const apiCall = doFetchApi
  const isApiActive = st.apiState !== API_STATE.inactive
  const creationJSONValue = creationJSON.current
  const isApiAssigning = st.apiState === API_STATE.assigning && creationJSONValue

  function buildPayload() {
    if (context !== 'course' || st.splitGroups === SPLIT.off) return {name: st.name}

    return {
      name: st.name,
      create_group_count: st.createGroupCount,
      create_group_member_count: st.createGroupMemberCount,
      split_groups: st.splitGroups,
      group_by_section: st.bySection ? '1' : '0',
      assign_async: true,
    }
  }

  function resetValues() {
    if (!closed) dispatch({ev: 'reset'})
  }

  useEffect(resetValues, [closed])

  async function onAssignmentCompletion(id: string) {
    creationJSON.current = undefined
    const groupSetUrl = `/api/v1/group_categories/${id}?includes[]=unassigned_users_count&includes[]=groups_count`
    const {json} = await apiCall({path: groupSetUrl})
    onDismiss(json)
  }

  function dismissDialog() {
    if (creationJSON.current?.url)
      showFlashSuccess(I18n.t('Group membership assignment will continue in the background'))()
    const result = creationJSON.current
    creationJSON.current = undefined
    onDismiss(result)
  }

  function isInvalidNumber(str: string) {
    const val = parseInt(str, 10)
    return Number.isNaN(val) || val < 0
  }

  function validateNameSection() {
    if (st.name.trim().length < 1) {
      dispatch({ev: 'error', name: I18n.t('Required')})
      return false
    }
    return true
  }

  function validateStructureSection() {
    let valid = true

    function structureError(str: string) {
      dispatch({ev: 'error', structure: str})
      valid = false
    }

    switch (st.splitGroups) {
      case SPLIT.byGroupCount:
        if (isInvalidNumber(st.createGroupCount)) structureError(I18n.t('Group count is invalid'))
        if (
          st.bySection &&
          studentSectionCount &&
          studentSectionCount > parseInt(st.createGroupCount, 10)
        )
          structureError(
            I18n.t('Must be at least one group per section; there are %{count} sections', {
              count: studentSectionCount,
            }),
          )
        break
      case SPLIT.byMemberCount:
        if (isInvalidNumber(st.createGroupMemberCount))
          structureError(I18n.t('Group membership count is invalid'))
        break
    }
    return valid
  }

  function isInputValid() {
    const nameSectionValid = validateNameSection()
    const structureSectionValid = validateStructureSection()
    return nameSectionValid && structureSectionValid
  }

  async function handleApiCall({path, body, method}: {path: string; body?: any; method?: string}) {
    try {
      return await apiCall({path, body, method})
    } catch (e: any) {
      if (e?.response instanceof Response) {
        const response = await e.response.json()

        const errors = response?.errors && Object.values(response.errors)[0]

        if (errors?.length && errors[0]?.message) {
          // we can only show 1 error, we might lose the other errors
          throw new Error(errors[0]?.message)
        }
      }
      throw e
    }
  }

  async function handleSubmit() {
    if (!isInputValid()) {
      const div = topElement.current?.parentElement
      if (div) div.scrollTop = 0
      return
    }

    let step = I18n.t('creating the Group Set')

    try {
      const body = buildPayload()
      const contextStem = context === 'course' ? 'courses' : 'accounts'
      const path = `/api/v1/${contextStem}/${contextId}/group_categories`
      dispatch({ev: 'api-change', to: 'submitting'})
      const {json} = (await handleApiCall({path, body, method: 'POST'})) as {json: any}
      showFlashSuccess(I18n.t('Group Set was successfully created'))()
      if (body.assign_async) {
        step = I18n.t('assigning members to the new groups')
        const assignPath = `/api/v1/group_categories/${json.id}/assign_unassigned_members`
        const assignBody = {group_by_section: body.group_by_section}
        const {json: assignJson} = (await handleApiCall({
          path: assignPath,
          body: assignBody,
          method: 'POST',
        })) as {json: any}
        if (ASYNC_ACTIVE_STATES.includes(assignJson.workflow_state)) {
          creationJSON.current = assignJson
          dispatch({ev: 'api-change', to: 'assigning'})
          return
        }
      }
      dispatch({ev: 'api-change', to: 'inactive'})
      onDismiss(json)
    } catch (e: any) {
      showFlashError(
        I18n.t('An error occurred while %{performingSomeTask}: %{errorMessage}', {
          performingSomeTask: step,
          errorMessage: e.message,
        }),
      )()
      dispatch({ev: 'api-change', to: 'inactive'})
      onDismiss(null)
    }
  }

  const renderDialogBody = () => (
    <Responsive
      match="media"
      query={{
        small: {maxWidth: 600},
      }}
      props={{
        small: {
          direction: 'column',
        },
      }}
      render={(props, _) => {
        return (
          <GroupContext.Provider value={stateToContext(st) as any}>
            <GroupSetName
              errormsg={st.errors.name}
              onChange={(newName: string) => dispatch({ev: 'name-change', to: newName})}
              elementRef={(el: HTMLElement | null) => {
                topElement.current = el
              }}
              {...props}
            />
            {context === 'course' && (
              <>
                <Divider />
                <GroupStructure
                  errormsg={st.errors.structure}
                  onChange={to => dispatch({ev: 'structure-change', to})}
                  {...props}
                />
              </>
            )}
          </GroupContext.Provider>
        )
      }}
    />
  )

  return (
    <Modal
      label={modalLabel()}
      open={!closed}
      onDismiss={dismissDialog}
      data-testid="modal-create-groupset"
    >
      <Modal.Header>
        <CloseButton
          data-testid="group-set-close"
          placement="end"
          offset="medium"
          onClick={dismissDialog}
          screenReaderLabel={I18n.t('Cancel')}
        />
        <Heading>{modalLabel()}</Heading>
      </Modal.Header>
      <Modal.Body id="foobar">
        {isApiAssigning ? (
          <AssignmentProgress
            url={creationJSONValue.url}
            apiCall={apiCall}
            onCompletion={onAssignmentCompletion}
          />
        ) : (
          renderDialogBody()
        )}
      </Modal.Body>
      <Modal.Footer>
        {isApiActive && <Spinner size="x-small" renderTitle={I18n.t('Saving')} />}
        <Button
          margin="none x-small"
          onClick={dismissDialog}
          interaction={isApiActive ? 'disabled' : 'enabled'}
        >
          {I18n.t('Cancel')}
        </Button>
        <Button
          data-testid="group-set-save"
          color="primary"
          margin="none x-small"
          interaction={areErrors || isApiActive ? 'disabled' : 'enabled'}
          onClick={handleSubmit}
        >
          {I18n.t('Save')}
        </Button>
      </Modal.Footer>
    </Modal>
  )
}

// Brings up the create groupset modal and returns a Promise that resolves when it is dismissed.
// The resolution value is either null if the dialog was dismissed without action or if an error
// occurred, or contains the object returned by the create API call. For testing
// purposes, it's also possible to pass in a function which will stand in for doFetchApi to mock
// the API call process. Note that it must return a Promise that resolves to the same data
// structure that doFetchApi returns.
export function renderCreateDialog(div: HTMLElement, mockApi?: typeof doFetchApi) {
  let root: Root | null = null
  return new Promise(resolve => {
    function onDismiss(result: any) {
      root?.render(<CreateOrEditSetModal mockApi={mockApi} closed={true} />)
      resolve(result)
    }
    const context = (ENV as any).context_asset_string.split('_')
    root = render(
      <CreateOrEditSetModal
        studentSectionCount={(ENV as any).student_section_count}
        context={context[0]}
        contextId={context[1]}
        onDismiss={onDismiss}
        mockApi={mockApi}
      />,
      div,
    )
  })
}
