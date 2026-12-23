/*
 * Copyright (C) 2023 - present Instructure, Inc.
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

import {extend} from '@canvas/backbone/utils'
import React from 'react'
import {render, rerender} from '@canvas/react'
import {useScope as createI18nScope} from '@canvas/i18n'
import ValidatedFormView from '@canvas/forms/backbone/views/ValidatedFormView'
import {each, keys, includes, filter, pick} from 'es-toolkit/compat'
import $, {param} from 'jquery'
import pluralize from '@canvas/util/stringPluralize'
import numberHelper from '@canvas/i18n/numberHelper'
import round from '@canvas/round'
import RichContentEditor from '@canvas/rce/RichContentEditor'
import {showFlashAlert} from '@canvas/alerts'
import EditViewTemplate from '../../jst/EditView.handlebars'
import userSettings from '@canvas/user-settings'
import File from '@canvas/files/backbone/models/File'
import MissingDateConfirmationModal from '../../react/MissingDateConfirmationModal'
import AssignmentGroupSelector from '@canvas/assignments/backbone/views/AssignmentGroupSelector'
import GroupCategorySelector, {
  GROUP_CATEGORY_SELECT,
} from '@canvas/groups/backbone/views/GroupCategorySelector'
import deparam from 'deparam'
import AllowedAttemptsWithState from '../../react/allowed_attempts/AllowedAttemptsWithState'
import UsageRightsSelectBox from '@canvas/files/react/components/UsageRightsSelectBox'
import * as returnToHelper from '@canvas/util/validateReturnToURL'
import setUsageRights from '@canvas/files/util/setUsageRights'
import '@canvas/jquery/jquery.toJSON'
import '@canvas/rails-flash-notifications'
import '@canvas/common/activateTooltips'
import {AnnotatedDocumentSelector} from '../../react/EditAssignment'
import {queryClient} from '@canvas/query'
import YAML from 'yaml'
import FormattedErrorMessage from '@canvas/assignments/react/FormattedErrorMessage'

const I18n = createI18nScope('assignment_editview')

const slice = [].slice

const ASSIGNMENT_GROUP_SELECTOR = '#assignment_group_selector'
const DESCRIPTION = '[name="description"]'
const SUBMISSION_TYPE = '[name="submission_type"]'
const ONLINE_SUBMISSION_TYPES = '#assignment_online_submission_types'
const NAME = '[name="name"]'
const ALLOW_FILE_UPLOADS = '#assignment_online_upload'
const ALLOW_ANNOTATED_DOCUMENT = '#assignment_annotated_document'
const ALLOW_ANNOTATED_DOCUMENT_INFO = '#assignment_annotated_document_info'
const RESTRICT_FILE_UPLOADS = '#assignment_restrict_file_extensions'
const RESTRICT_FILE_UPLOADS_OPTIONS = '#restrict_file_extensions_container'
const ANNOTATED_DOCUMENT_OPTIONS = '#annotated_document_chooser_container'
const ALLOWED_EXTENSIONS = '#allowed_extensions_container'
const GRADING_TYPE_SELECTOR = '#grading_type_selector'
const GRADED_ASSIGNMENT_FIELDS = '#graded_assignment_fields'
const ALLOWED_ATTEMPTS_CONTAINER = '#allowed_attempts_fields'
const GROUP_CATEGORY_SELECTOR = '#group_category_selector'
const ASSIGNMENT_POINTS_POSSIBLE = '#assignment_points_possible'
const ASSIGNMENT_POINTS_CHANGE_WARN = '#point_change_warning'
const GROUP_CATEGORY_BOX = '#has_group_category'
const SUPPRESS_FROM_GRADEBOOK = '#assignment_suppress_from_gradebook'
const USAGE_RIGHTS_CONTAINER = '#annotated_document_usage_rights_container'
const USAGE_RIGHTS_SELECTOR = '#usageRightSelector'
const COPYRIGHT_HOLDER = '#copyrightHolder'
const CREATIVE_COMMONS_SELECTION = '#creativeCommonsSelection'
const ASSIGNMENT_NAME_INPUT_NAME = 'name'
const POINTS_POSSIBLE_INPUT_NAME = 'points_possible'
const ALLOWED_EXTENSIONS_INPUT_NAME = 'allowed_extensions'
const ONLINE_SUBMISSION_CHECKBOXES_GROUP = 'online_submission_types[online_text_entry]'
const USAGE_RIGHTS_SELECT = 'usage_rights_use_justification'

function syncRender(existingRoot, element, container) {
  if (!existingRoot) return render(element, container, {sync: true})
  rerender(existingRoot, element, {sync: true})
  return existingRoot
}

/*
xsslint safeString.identifier srOnly
 */

RichContentEditor.preloadRemoteModule()

extend(EditView, ValidatedFormView)

function EditView() {
  this._validateAllowedAttempts = this._validateAllowedAttempts.bind(this)
  this._validatePointsPossible = this._validatePointsPossible.bind(this)
  this._validateAllowedExtensions = this._validateAllowedExtensions.bind(this)
  this._validateSubmissionTypes = this._validateSubmissionTypes.bind(this)
  this._validateTitle = this._validateTitle.bind(this)
  this.validateBeforeSave = this.validateBeforeSave.bind(this)
  this._filterAllowedExtensions = this._filterAllowedExtensions.bind(this)
  this._inferSubmissionTypes = this._inferSubmissionTypes.bind(this)
  this.onSaveFail = this.onSaveFail.bind(this)
  this.submit = this.submit.bind(this)
  this.saveFormData = this.saveFormData.bind(this)
  this.getFormData = this.getFormData.bind(this)
  this._datesDifferIgnoringSeconds = this._datesDifferIgnoringSeconds.bind(this)
  this._attachEditorToDescription = this._attachEditorToDescription.bind(this)
  this.toJSON = this.toJSON.bind(this)
  this.afterRender = this.afterRender.bind(this)
  this.handleSubmissionTypeChange = this.handleSubmissionTypeChange.bind(this)
  this.handleGradingTypeChange = this.handleGradingTypeChange.bind(this)
  this.handleRestrictFileUploadsChange = this.handleRestrictFileUploadsChange.bind(this)
  this.unmountAnnotatedDocumentUsageRightsSelectBox =
    this.unmountAnnotatedDocumentUsageRightsSelectBox.bind(this)
  this.renderAnnotatedDocumentUsageRightsSelectBox =
    this.renderAnnotatedDocumentUsageRightsSelectBox.bind(this)
  this.fetchAttachmentFile = this.fetchAttachmentFile.bind(this)
  this.getAnnotatedDocumentUsageRights = this.getAnnotatedDocumentUsageRights.bind(this)
  this.setAnnotatedDocumentUsageRights = this.setAnnotatedDocumentUsageRights.bind(this)
  this.shouldRenderUsageRights = this.shouldRenderUsageRights.bind(this)
  this.unmountAnnotatedDocumentSelector = this.unmountAnnotatedDocumentSelector.bind(this)
  this.renderAnnotatedDocumentSelector = this.renderAnnotatedDocumentSelector.bind(this)
  this.getAnnotatedDocument = this.getAnnotatedDocument.bind(this)
  this.setAnnotatedDocument = this.setAnnotatedDocument.bind(this)
  this.getAnnotatedDocumentContainer = this.getAnnotatedDocumentContainer.bind(this)
  this.toggleAnnotatedDocument = this.toggleAnnotatedDocument.bind(this)
  this.toggleRestrictFileUploads = this.toggleRestrictFileUploads.bind(this)
  this.cacheAssignmentSettings = this.cacheAssignmentSettings.bind(this)
  this.setDefaultsIfNew = this.setDefaultsIfNew.bind(this)
  this.handlePointsChange = this.handlePointsChange.bind(this)
  this.settingsToCache = this.settingsToCache.bind(this)
  this.handleCancel = this.handleCancel.bind(this)
  this.handleMessageEvent = this.handleMessageEvent.bind(this)
  window.addEventListener('message', this.handleMessageEvent.bind(this))
  this.hideErrors = this.hideErrors.bind(this)
  this.errorRoots = {}

  return EditView.__super__.constructor.apply(this, arguments)
}
EditView.prototype.template = EditViewTemplate

EditView.prototype.dontRenableAfterSaveSuccess = true

EditView.prototype.els = {
  ...EditView.prototype.els,
  ...(function () {
    const els = {}
    els['' + DESCRIPTION] = '$description'
    els['' + SUBMISSION_TYPE] = '$submissionType'
    els['' + ONLINE_SUBMISSION_TYPES] = '$onlineSubmissionTypes'
    els['' + NAME] = '$name'
    els['' + ALLOW_FILE_UPLOADS] = '$allowFileUploads'
    els['' + ALLOW_ANNOTATED_DOCUMENT] = '$allowAnnotatedDocument'
    els['' + ALLOW_ANNOTATED_DOCUMENT_INFO] = '$allowAnnotatedDocumentInfo'
    els['' + RESTRICT_FILE_UPLOADS] = '$restrictFileUploads'
    els['' + RESTRICT_FILE_UPLOADS_OPTIONS] = '$restrictFileUploadsOptions'
    els['' + ANNOTATED_DOCUMENT_OPTIONS] = '$annotatedDocumentOptions'
    els['' + ALLOWED_EXTENSIONS] = '$allowedExtensions'
    els['' + GRADED_ASSIGNMENT_FIELDS] = '$gradedAssignmentFields'
    els['' + ALLOWED_ATTEMPTS_CONTAINER] = '$allowedAttemptsContainer'
    els['' + ASSIGNMENT_POINTS_POSSIBLE] = '$assignmentPointsPossible'
    els['' + ASSIGNMENT_POINTS_CHANGE_WARN] = '$pointsChangeWarning'
    els['' + SUPPRESS_FROM_GRADEBOOK] = '$suppressAssignment'
    return els
  })(),
}

EditView.prototype.events = {
  ...EditView.prototype.events,
  ...(function () {
    const events = {}
    events['click .cancel_button'] = 'handleCancel'
    events['click .save_and_publish'] = 'saveAndPublish'
    events['change ' + SUBMISSION_TYPE] = 'handleSubmissionTypeChange'
    events['change ' + RESTRICT_FILE_UPLOADS] = 'handleRestrictFileUploadsChange'
    events['change ' + ALLOW_FILE_UPLOADS] = 'toggleRestrictFileUploads'
    events['change ' + ALLOW_ANNOTATED_DOCUMENT] = 'toggleAnnotatedDocument'
    events['change #assignment_points_possible'] = 'handlePointsChange'
    events['change ' + GROUP_CATEGORY_BOX] = 'handleGroupCategoryChange'
    events['change ' + SUPPRESS_FROM_GRADEBOOK] = 'handlesuppressFromGradebookChange'
    events['input ' + `[name="${ASSIGNMENT_NAME_INPUT_NAME}"]`] = 'validateInput'
    events['input ' + `[name="${ALLOWED_EXTENSIONS_INPUT_NAME}"]`] = 'validateInput'
    events['input ' + `[name="${POINTS_POSSIBLE_INPUT_NAME}"]`] = 'validateInput'
    events['change #assignment_online_submission_types input[type="checkbox"]'] =
      'handleOnlineSubmissionCheckboxToggle'
    events['change #' + GROUP_CATEGORY_SELECT] = 'clearGroupSetErrors'
    return events
  })(),
}

EditView.child('assignmentGroupSelector', '' + ASSIGNMENT_GROUP_SELECTOR)

EditView.child('gradingTypeSelector', '' + GRADING_TYPE_SELECTOR)

EditView.child('groupCategorySelector', '' + GROUP_CATEGORY_SELECTOR)


EditView.prototype.initialize = function (options) {
  EditView.__super__.initialize.apply(this, arguments)
  this.assignment = this.model
  this.setDefaultsIfNew()
  this.dueDateOverrideView = options.views['js-assignment-overrides']

  this.on(
    'success',
    (function (_this) {
      return function () {
        const annotatedDocument = _this.getAnnotatedDocument()
        let ref
        if (
          !!annotatedDocument &&
          ((ref = _this.assignment.get('submission_types')) != null
            ? ref.includes('student_annotation')
            : void 0)
        ) {
          const usageRights = _this.getAnnotatedDocumentUsageRights()
          const annotatedDocumentModel = new File(annotatedDocument, {
            parse: true,
          })
          return setUsageRights(
            [annotatedDocumentModel],
            usageRights,
            function () {},
            annotatedDocument.contextId,
            annotatedDocument.contextType,
          ).always(function () {
            _this.unwatchUnload()
            return _this.redirectAfterSave()
          })
        } else {
          _this.unwatchUnload()
          return _this.redirectAfterSave()
        }
      }
    })(this),
  )
  this.gradingTypeSelector.on('change:gradingType', this.handleGradingTypeChange)
  return (this.cannotEditGrades = !options.canEditGrades)
}

EditView.prototype.handleCancel = function (ev) {
  ev.preventDefault()
  this.cancel()
  return this.redirectAfterCancel()
}

EditView.prototype.settingsToCache = function () {
  return [
    'assignment_group_id',
    'grading_type',
    'submission_type',
    'submission_types',
    'points_possible',
    'allowed_extensions',
    'group_category_id',
    'grade_group_students_individually',
    'allowed_attempts',
  ]
}

EditView.prototype.handleOnlineSubmissionCheckboxToggle = function (_e) {
  const containerId = `${ONLINE_SUBMISSION_CHECKBOXES_GROUP}_errors`
  this.errorRoots[containerId]?.unmount()
  delete this.errorRoots[containerId]

  document.getElementById('online_entry_options_asterisk')?.classList.remove('error-text')
}

EditView.prototype.clearGroupSetErrors = function (_e) {
  const containerId = `${GROUP_CATEGORY_SELECT}_errors`
  this.hideErrors(containerId)
}

EditView.prototype.handlePointsChange = function (ev) {
  ev.preventDefault()
  if (numberHelper.validate(this.$assignmentPointsPossible.val())) {
    const newPoints = round(numberHelper.parse(this.$assignmentPointsPossible.val()), 2)
    this.$assignmentPointsPossible.val(I18n.n(newPoints))
  }
  if (this.assignment.hasSubmittedSubmissions()) {
    return this.$pointsChangeWarning.toggleAccessibly(
      this.$assignmentPointsPossible.val() !== '' + this.assignment.pointsPossible(),
    )
  }
}

EditView.prototype.checkboxAccessibleAdvisory = function (box) {
  let advisory
  const label = box.parent()
  const srOnly =
    box === this.$groupCategoryBox || box === this.$suppressAssignment ? '' : 'screenreader-only'
  advisory = label.find('div.accessible_label')
  if (!advisory.length) {
    advisory = $(
      "<div class='" + srOnly + " accessible_label' style='font-size: 0.9em'></div>",
    ).appendTo(label)
  }
  return advisory
}

EditView.prototype.setImplicitCheckboxValue = function (box, value) {
  return $("input[type='hidden'][name='" + box.attr('name') + "']", box.parent()).attr(
    'value',
    value,
  )
}

EditView.prototype.disableCheckbox = function (box, message) {
  box
    .prop('disabled', true)
    .parent()
    .attr('data-tooltip', 'top')
    .data('tooltip', {
      disabled: false,
    })
    .attr('title', message)
  this.setImplicitCheckboxValue(box, box.prop('checked') ? '1' : '0')
  return this.checkboxAccessibleAdvisory(box).text(message)
}

EditView.prototype.enableCheckbox = function (box) {
  if (box.prop('disabled')) {
    if (this.assignment.inClosedGradingPeriod()) {
      return
    }
    box
      .prop('disabled', false)
      .parent()
      .timeoutTooltip()
      .timeoutTooltip('disable')
      .removeAttr('data-tooltip')
      .removeAttr('title')
    this.setImplicitCheckboxValue(box, '0')
    return this.checkboxAccessibleAdvisory(box).text('')
  }
}

EditView.prototype.handlesuppressFromGradebookChange = function () {
  return this.model.suppressAssignment(this.$suppressAssignment.prop('checked'))
}

EditView.prototype.handleGroupCategoryChange = function () {
  // clear any errors
  this.clearGroupSetErrors()
  if (this.$groupCategoryBox.prop('checked')) {
    this.disableCheckbox(
      this.$allowAnnotatedDocument,
      I18n.t('Student annotation assignments are not currently supported for group assignments'),
    )
  } else {
    this.enableCheckbox(this.$allowAnnotatedDocument)
  }
}

EditView.prototype.setDefaultsIfNew = function () {
  if (this.assignment.isNew()) {
    if (userSettings.contextGet('new_assignment_settings')) {
      each(
        this.settingsToCache(),
        (function (_this) {
          return function (setting) {
            let ref, setting_from_cache
            setting_from_cache = userSettings.contextGet('new_assignment_settings')[setting]
            if (setting_from_cache === '1' || setting_from_cache === '0') {
              setting_from_cache = parseInt(setting_from_cache, 10)
            }
            if (
              setting_from_cache &&
              (_this.assignment.get(setting) == null ||
                ((ref = _this.assignment.get(setting)) != null ? ref.length : void 0) === 0)
            ) {
              _this.assignment.set(setting, setting_from_cache)
            }
            if (setting_from_cache && setting === 'allowed_attempts') {
              setting_from_cache = parseInt(setting_from_cache, 10)
              if (Number.isNaN(setting_from_cache)) {
                setting_from_cache = -1
              }
              return _this.assignment.set(setting, setting_from_cache)
            }
          }
        })(this),
      )
    }
    if (this.assignment.submissionTypes().length === 0) {
      return this.assignment.submissionTypes(['online'])
    }
  }
}

EditView.prototype.cacheAssignmentSettings = function () {
  const formData = this.getFormData()
  const keys = slice.call(this.settingsToCache())
  const new_assignment_settings = pick(formData, ...keys)
  return userSettings.contextSet('new_assignment_settings', new_assignment_settings)
}

EditView.prototype.clearAllowedExtensionsAndErrors = function () {
  this.getElement(ALLOWED_EXTENSIONS_INPUT_NAME).value = ''
  this.hideErrors('allowed_extensions_errors')
}

EditView.prototype.toggleRestrictFileUploads = function () {
  const fileUploadsAllowed = this.$allowFileUploads.prop('checked')
  if (fileUploadsAllowed) this.clearAllowedExtensionsAndErrors()
  return this.$restrictFileUploadsOptions.toggleAccessibly(fileUploadsAllowed)
}

EditView.prototype.disableGroupsForAnnotation = function () {
  this.disableCheckbox(
    this.$groupCategoryBox,
    I18n.t('Group assignments do not currently support student annotation assignments'),
  )
}

EditView.prototype.toggleAnnotatedDocument = function () {
  this.hideErrors('online_submission_types[student_annotation]_errors')
  this.$annotatedDocumentOptions.toggleAccessibly(this.$allowAnnotatedDocument.prop('checked'))
  if (this.$allowAnnotatedDocument.prop('checked')) {
    this.disableGroupsForAnnotation()
    this.renderAnnotatedDocumentSelector()
    if (this.shouldRenderUsageRights()) {
      this.renderAnnotatedDocumentUsageRightsSelectBox()
    }
    return this.$allowAnnotatedDocumentInfo.show()
  } else {
    if (this.model.canGroup()) {
      this.enableCheckbox(this.$groupCategoryBox)
    }
    this.unmountAnnotatedDocumentSelector()
    if (this.shouldRenderUsageRights()) {
      this.unmountAnnotatedDocumentUsageRightsSelectBox()
    }
    return this.$allowAnnotatedDocumentInfo.hide()
  }
}

EditView.prototype.getAnnotatedDocumentContainer = function () {
  return document.querySelector('#annotated_document_chooser_container')
}

EditView.prototype.setAnnotatedDocument = function (file) {
  const $annotatableAttachmentInput = document.getElementById('annotatable_attachment_id')
  this.annotatedDocument = file
  if (this.annotatedDocument === null) return ($annotatableAttachmentInput.value = '')
  else return ($annotatableAttachmentInput.value = this.annotatedDocument.id)
}

EditView.prototype.getAnnotatedDocument = function () {
  return this.annotatedDocument
}

EditView.prototype.renderAnnotatedDocumentSelector = function () {
  this.hideErrors('online_submission_types[student_annotation]_errors')
  const props = {
    attachment: this.getAnnotatedDocument(),
    defaultUploadFolderId: ENV.ROOT_FOLDER_ID,
    onRemove: (function (_this) {
      return function (fileInfo) {
        $.screenReaderFlashMessageExclusive(
          I18n.t('removed %{filename}', {
            filename: fileInfo.name,
          }),
        )
        _this.setAnnotatedDocument(null)
        _this.renderAnnotatedDocumentSelector()
        if (_this.shouldRenderUsageRights()) {
          return _this.renderAnnotatedDocumentUsageRightsSelectBox()
        }
      }
    })(this),
    onSelect: (function (_this) {
      return function (fileInfo) {
        $.screenReaderFlashMessageExclusive(
          I18n.t('selected %{filename}', {
            filename: fileInfo.name,
          }),
        )
        const match = fileInfo.src.match(/\/(\w+)\/(\d+)\/files\/.*/)
        _this.setAnnotatedDocument({
          id: fileInfo.id,
          name: fileInfo.name,
          contextType: match[1],
          contextId: match[2],
        })
        _this.renderAnnotatedDocumentSelector()
        if (_this.shouldRenderUsageRights()) {
          return _this.renderAnnotatedDocumentUsageRightsSelectBox()
        }
      }
    })(this),
  }
  const element = React.createElement(AnnotatedDocumentSelector, props)
  const container = this.getAnnotatedDocumentContainer()
  this.annotatedDocumentRoot = syncRender(this.annotatedDocumentRoot, element, container)
}

EditView.prototype.unmountAnnotatedDocumentSelector = function () {
  this.annotatedDocumentRoot?.unmount()
  this.annotatedDocumentRoot = null
  return this.setAnnotatedDocument(null)
}

EditView.prototype.shouldRenderUsageRights = function () {
  return ENV.USAGE_RIGHTS_REQUIRED
}

EditView.prototype.setAnnotatedDocumentUsageRights = function (usageRights) {
  this.annotatedDocumentUsageRights = usageRights
  if (this.annotatedDocumentUsageRights === null) {
    return
  }
  $(USAGE_RIGHTS_SELECTOR)
    .val(this.annotatedDocumentUsageRights.use_justification)
    .trigger('change')
  $(USAGE_RIGHTS_SELECTOR)
    .get(0)
    .dispatchEvent(
      new Event('change', {
        bubbles: true,
      }),
    )
  if ($(CREATIVE_COMMONS_SELECTION).length) {
    $(CREATIVE_COMMONS_SELECTION).val(this.annotatedDocumentUsageRights.license)
  }
  return $(COPYRIGHT_HOLDER).val(this.annotatedDocumentUsageRights.legal_copyright)
}

EditView.prototype.getAnnotatedDocumentUsageRights = function () {
  const useJustification = $(USAGE_RIGHTS_SELECTOR).val()
  const annotatedDocumentUsageRights = {}
  annotatedDocumentUsageRights.use_justification = useJustification
  this.$creativeCommonsSelection = $('' + CREATIVE_COMMONS_SELECTION)
  if (useJustification === 'creative_commons' && this.$creativeCommonsSelection.length) {
    annotatedDocumentUsageRights.license = this.$creativeCommonsSelection.val()
  }
  annotatedDocumentUsageRights.legal_copyright = $(COPYRIGHT_HOLDER).val()
  return annotatedDocumentUsageRights
}

EditView.prototype.fetchAttachmentFile = function (fileId, callback, errorCallback) {
  const baseUrl = '/api/v1/files/' + fileId
  const params = {
    include: ['usage_rights'],
  }
  const url = baseUrl + '?' + param(params)
  return $.getJSON(url)
    .pipe(function (response) {
      return callback(response)
    })
    .fail(function () {
      return errorCallback()
    })
}

EditView.prototype.renderAnnotatedDocumentUsageRightsSelectBox = function () {
  let contextId, contextType, self
  const annotatedDocument = this.getAnnotatedDocument()
  if (annotatedDocument) {
    contextType = annotatedDocument.contextType
    contextId = annotatedDocument.contextId
    const clearUsageRightsErrors = () => {
      $(document).trigger('validateUsageRightsSelectedValue', {error: false})
      this.hideErrors('usage_rights_use_justification_errors')
    }
    const element = React.createElement(UsageRightsSelectBox, {
      contextType,
      contextId,
      hideErrors: clearUsageRightsErrors,
    })
    const container = document.querySelector(USAGE_RIGHTS_CONTAINER)
    this.usageRightsRoot = syncRender(this.usageRightsRoot, element, container)
    $(USAGE_RIGHTS_CONTAINER + ' .UsageRightsSelectBox__container').addClass('edit-view')
    self = this
    return this.fetchAttachmentFile(
      annotatedDocument.id,
      function (document) {
        return self.setAnnotatedDocumentUsageRights(document.usage_rights)
      },
      function () {
        const message = I18n.t('Failed to load student annotation file data.')
        $.flashError(message)
        return $.screenReaderFlashMessage(message)
      },
    )
  } else if (this.shouldRenderUsageRights()) {
    return this.unmountAnnotatedDocumentUsageRightsSelectBox()
  }
}

EditView.prototype.unmountAnnotatedDocumentUsageRightsSelectBox = function () {
  this.usageRightsRoot?.unmount()
  this.usageRightsRoot = null
  return this.setAnnotatedDocumentUsageRights(null)
}

EditView.prototype.handleRestrictFileUploadsChange = function () {
  const fileUploadsRestricted = this.$restrictFileUploads.prop('checked')
  if (fileUploadsRestricted) this.clearAllowedExtensionsAndErrors()
  return this.$allowedExtensions.toggleAccessibly(fileUploadsRestricted)
}

EditView.prototype.handleGradingTypeChange = function (gradingType) {
  const isNotGraded = gradingType === 'not_graded'
  this.$gradedAssignmentFields.toggleAccessibly(!isNotGraded)
  return this.handleSubmissionTypeChange(null)
}

EditView.prototype.handleSubmissionTypeChange = function (_ev) {
  if (this.$submissionType.length === 0) return
  const subVal = this.$submissionType.val()
  this.$onlineSubmissionTypes.toggleAccessibly(subVal === 'online')
  this.$allowedAttemptsContainer.toggleAccessibly(subVal === 'online')
}

EditView.prototype.validateGuidData = function (event) {
  const data = event.data.data

  // If data is a string, convert it to an array for consistent processing
  const dataArray = Array.isArray(data) ? data : [data]
  const regexPattern =
    /^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$/

  for (const str of dataArray) {
    if (!regexPattern.test(str)) {
      return false
    }
  }
  return dataArray
}

EditView.prototype.handleMessageEvent = function (event) {
  if (event?.data?.subject !== 'assignment.set_ab_guid') {
    return
  }
  const abGuid = this.validateGuidData(event)
  if (abGuid) {
    this.assignment.set('ab_guid', abGuid)
  }
}

EditView.prototype.afterRender = function () {
  this.$groupCategoryBox = $('' + GROUP_CATEGORY_BOX)
  this.renderAllowedAttempts()

  this._attachEditorToDescription()
  this.handleSubmissionTypeChange()
  this.handleGroupCategoryChange()
  if (ENV.ANNOTATED_DOCUMENT) {
    this.setAnnotatedDocument({
      id: ENV.ANNOTATED_DOCUMENT.id,
      name: ENV.ANNOTATED_DOCUMENT.display_name,
      contextType: pluralize(ENV.ANNOTATED_DOCUMENT.context_type).toLowerCase(),
      contextId: ENV.ANNOTATED_DOCUMENT.context_id,
    })
  }
  if (this.$allowAnnotatedDocument.prop('checked')) {
    this.disableGroupsForAnnotation()
    this.renderAnnotatedDocumentSelector()
    this.$allowAnnotatedDocumentInfo.show()
  } else {
    this.$allowAnnotatedDocumentInfo.hide()
  }
  if (this.shouldRenderUsageRights()) {
    this.renderAnnotatedDocumentUsageRightsSelectBox()
  }
  if (this.assignment.inClosedGradingPeriod()) {
    this.disableFields()
  }
  return this
}

EditView.prototype.toJSON = function () {
  const data = this.assignment.toView()

  return Object.assign(data, {
    assignment_attempts:
      typeof ENV !== 'undefined' && ENV !== null ? ENV.assignment_attempts_enabled : void 0,
    isLargeRoster:
      (typeof ENV !== 'undefined' && ENV !== null ? ENV.IS_LARGE_ROSTER : void 0) || false,
    cannotEditGrades: this.cannotEditGrades,
  })
}

EditView.prototype._attachEditorToDescription = function () {
  return RichContentEditor.loadNewEditor(this.$description, {
    focus: true,
    manageParent: true,
    resourceType: 'assignment.body',
    resourceId: this.assignment.id,
  })
}

// -- Data for Submitting --
EditView.prototype._datesDifferIgnoringSeconds = function (newDate, originalDate) {
  const newWithoutSeconds = new Date(newDate)
  const originalWithoutSeconds = new Date(originalDate)
  // Since a user can't edit the seconds field in the UI and the form also
  // thinks that the seconds is always set to 00, we compare by everything
  // except seconds.
  originalWithoutSeconds.setSeconds(0)
  newWithoutSeconds.setSeconds(0)
  return originalWithoutSeconds.getTime() !== newWithoutSeconds.getTime()
}

EditView.prototype._adjustDateValue = function (newDate, originalDate) {
  // If the minutes value of the due date is 59, set the seconds to 59 so
  // the assignment ends up due one second before the following hour.
  // Otherwise, set it to 0 seconds.
  //
  // If the user has not changed the due date, don't touch the seconds value
  // (so that we don't clobber a due date set by the API).
  if (!newDate) {
    return null
  }
  const adjustedDate = new Date(newDate)
  originalDate = new Date(originalDate)
  if (this._datesDifferIgnoringSeconds(adjustedDate, originalDate)) {
    adjustedDate.setSeconds(adjustedDate.getMinutes() === 59 ? 59 : 0)
  } else {
    adjustedDate.setSeconds(originalDate.getSeconds())
  }
  return adjustedDate.toISOString()
}

EditView.prototype.getFormData = function () {
  let data
  data = EditView.__super__.getFormData.apply(this, arguments)
  data = this._inferSubmissionTypes(data)
  data = this._filterAllowedExtensions(data)
  data.ab_guid = this.assignment.get('ab_guid')
  if (
    this.groupCategorySelector &&
    !(typeof ENV !== 'undefined' && ENV !== null ? ENV.IS_LARGE_ROSTER : void 0)
  ) {
    data = this.groupCategorySelector.filterFormData(data)
  }
  const defaultDates = this.dueDateOverrideView.getDefaultDueDate()
  if (defaultDates != null) {
    data.due_at = this._adjustDateValue(defaultDates.get('due_at'), this.model.dueAt())
    data.lock_at = this._adjustDateValue(defaultDates.get('lock_at'), this.model.lockAt())
    data.unlock_at = this._adjustDateValue(defaultDates.get('unlock_at'), this.model.unlockAt())
  } else {
    data.due_at = null
    data.lock_at = null
    data.unlock_at = null
  }

  data.assignment_overrides = this.dueDateOverrideView.getOverrides()
  data.only_visible_to_overrides = this.dueDateOverrideView.setOnlyVisibleToOverrides()

  if (this.shouldPublish) {
    data.published = true
  }
  if (data.points_possible) {
    data.points_possible = round(numberHelper.parse(data.points_possible), 2)
  }

  return data
}

EditView.prototype._ensureMissingDateModal = function () {
  if (this._missingDateModalRef) return
  this._missingDateModalRef = React.createRef()
  const mountPoint = document.createElement('div')
  document.body.appendChild(mountPoint)
  const _this = this
  render(
    <MissingDateConfirmationModal
      ref={this._missingDateModalRef}
      onContinue={() => ValidatedFormView.prototype.submit.call(_this)}
    />,
    mountPoint,
    {sync: true},
  )
}

EditView.prototype.submit = function (event) {
  event.preventDefault()
  event.stopPropagation()
  this.cacheAssignmentSettings()
  if (
    (ENV.ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS ||
      !this.dueDateOverrideView.containsDiffTagOverrides()) &&
    this.dueDateOverrideView.containsSectionsWithoutOverrides()
  ) {
    this._ensureMissingDateModal()
    this._missingDateModalRef.current.open()
  } else {
    return EditView.__super__.submit.apply(this, arguments)
  }
}

EditView.prototype.saveAndPublish = function (event) {
  this.shouldPublish = true
  this.disableWhileLoadingOpts = {
    buttons: ['.save_and_publish'],
  }
  return this.submit(event)
}

EditView.prototype.onSaveFail = function (xhr) {
  this.shouldPublish = false
  this.disableWhileLoadingOpts = {}

  if (xhr?.responseJSON?.errors && typeof xhr.responseJSON.errors === 'string') {
    showFlashAlert({
      message: xhr.responseJSON.errors,
      type: 'error',
    })
  }

  return EditView.__super__.onSaveFail.call(this, xhr)
}

EditView.prototype._inferSubmissionTypes = function (assignmentData) {
  let types
  if (assignmentData.grading_type === 'not_graded') {
    assignmentData.submission_types = ['not_graded']
  } else if (assignmentData.submission_type === 'online') {
    types = filter(keys(assignmentData.online_submission_types), function (k) {
      return assignmentData.online_submission_types[k] === '1'
    })
    assignmentData.submission_types = types
  } else {
    assignmentData.submission_types = [assignmentData.submission_type]
  }
  delete assignmentData.online_submission_type
  delete assignmentData.online_submission_types
  return assignmentData
}

EditView.prototype._filterAllowedExtensions = function (data) {
  const restrictFileExtensions = data.restrict_file_extensions
  delete data.restrict_file_extensions
  const allowFileUploads = this.$allowFileUploads.prop('checked')
  if (restrictFileExtensions === '1' && allowFileUploads) {
    data.allowed_extensions = filter(data.allowed_extensions.split(','), function (ext) {
      return $.trim(ext.toString()).length > 0
    })
  } else {
    data.allowed_extensions = null
  }
  return data
}

EditView.prototype.fieldSelectors = Object.assign(
  AssignmentGroupSelector.prototype.fieldSelectors,
  GroupCategorySelector.prototype.fieldSelectors,
  {
    usage_rights_use_justification: USAGE_RIGHTS_SELECTOR,
  },
  {
    usage_rights_legal_copyright: COPYRIGHT_HOLDER,
  },
)

EditView.prototype.showErrors = function (errors) {
  errors = this.sortErrorsByVerticalScreenPosition(errors)
  let shouldFocus = true
  Object.entries(errors).forEach(([key, value]) => {
    // For this to function properly
    // the error containers must have an ID formatted as ${key}_errors.
    const errorsContainerID = `${key}_errors`
    const errorsContainer = document.getElementById(errorsContainerID)
    if (errorsContainer) {
      const noMargin = ['allowed_attempts', ONLINE_SUBMISSION_CHECKBOXES_GROUP].includes(key)
      const marginTop = [
        ASSIGNMENT_NAME_INPUT_NAME,
        POINTS_POSSIBLE_INPUT_NAME,
        ALLOWED_EXTENSIONS_INPUT_NAME,
        GROUP_CATEGORY_SELECT,
      ].includes(key)
      const errorElement = (
        <FormattedErrorMessage
          message={value[0].message}
          margin={noMargin ? '0' : marginTop ? 'xx-small 0 0 0' : '0 0 0 medium'}
          iconMargin={value[0].longMessage ? '0 xx-small medium 0' : '0 xx-small xxx-small 0'}
        />
      )
      this.errorRoots[errorsContainerID] = syncRender(
        this.errorRoots[errorsContainerID],
        errorElement,
        errorsContainer,
      )
      delete errors[key]
      const element = this.getElement(key)
      if (element) {
        element.setAttribute('aria-describedby', errorsContainerID)

        if (
          [
            ASSIGNMENT_NAME_INPUT_NAME,
            POINTS_POSSIBLE_INPUT_NAME,
            ALLOWED_EXTENSIONS_INPUT_NAME,
            GROUP_CATEGORY_SELECT,
            USAGE_RIGHTS_SELECT,
          ].includes(key)
        ) {
          this.getElement(key)?.classList.add('error-outline')
        }

        if (shouldFocus) {
          element.focus()
          shouldFocus = false
        }
      }

      if (key === ASSIGNMENT_NAME_INPUT_NAME) {
        document.getElementById('assignment_name_asterisk')?.classList.add('error-text')
      }

      if (key === ONLINE_SUBMISSION_CHECKBOXES_GROUP) {
        document.getElementById('online_entry_options_asterisk')?.classList.add('error-text')
      }
    }
  })

  // override view handles displaying override errors, remove them
  // before calling super
  delete errors.assignmentOverrides
  EditView.__super__.showErrors.call(this, errors)
}

EditView.prototype.sortErrorsByVerticalScreenPosition = function (errors) {
  return Object.entries(errors)
    .map(([errorKey, errorMessage]) => {
      const errorElement = this.getElement(errorKey)
      if (!errorElement) return null

      const elementRect = errorElement.getBoundingClientRect()
      const verticalPosition = elementRect.top + window.scrollY
      return {errorKey, errorMessage, verticalPosition}
    })
    .filter(errorEntry => errorEntry !== null)
    .sort((firstError, secondError) => firstError.verticalPosition - secondError.verticalPosition)
    .reduce((sortedErrors, errorEntry) => {
      sortedErrors[errorEntry.errorKey] = errorEntry.errorMessage
      return sortedErrors
    }, {})
}

EditView.prototype.getElement = function (key) {
  const byId = document.getElementById(key)
  if (byId) return byId

  // This check is necessary because some elements may share the same name attribute
  // but have the `hidden` attribute set.
  // These hidden elements should be excluded from the selection to ensure
  // we only target visible elements in the DOM.
  const byName = document.querySelector(`[name="${key}"]:not([type="hidden"])`)
  if (byName) return byName

  const byCustomSelector = document.querySelector(EditView.prototype.fieldSelectors[key])
  if (byCustomSelector) return byCustomSelector

  return null
}

EditView.prototype.hideErrors = function (containerId) {
  if (containerId) {
    this.errorRoots[containerId]?.unmount()
    delete this.errorRoots[containerId]

    const key = containerId.replace(/_errors$/, '')
    if (
      [
        ASSIGNMENT_NAME_INPUT_NAME,
        POINTS_POSSIBLE_INPUT_NAME,
        ALLOWED_EXTENSIONS_INPUT_NAME,
        GROUP_CATEGORY_SELECT,
        USAGE_RIGHTS_SELECT,
      ].includes(key)
    ) {
      const element = this.getElement(key)
      element?.classList.remove('error-outline')
    }
    if (key === ASSIGNMENT_NAME_INPUT_NAME) {
      document.getElementById('assignment_name_asterisk')?.classList.remove('error-text')
    }
  }
}

EditView.prototype.validateBeforeSave = function (data, errors) {
  errors = this._validateTitle(data, errors)
  errors = this._validateSubmissionTypes(data, errors)
  errors = this._validateAllowedExtensions(data, errors)
  errors = this.assignmentGroupSelector.validateBeforeSave(data, errors)
  if (
    this.groupCategorySelector &&
    !(typeof ENV !== 'undefined' && ENV !== null ? ENV.IS_LARGE_ROSTER : void 0)
  ) {
    errors = this.groupCategorySelector.validateBeforeSave(data, errors)
  }
  errors = this._validatePointsPossible(data, errors)
  errors = this._validateAllowedAttempts(data, errors)
  const data2 = {
    assignment_overrides: this.dueDateOverrideView.getAllDates(),
  }
  errors = this.dueDateOverrideView.validateBeforeSave(data2, errors)
  const sectionViewRef = document.getElementById(
    'manage-assign-to-container',
  )?.reactComponentInstance

  const invalidInput = sectionViewRef?.focusErrors()
  if (invalidInput) {
    errors.invalid_card = {$input: null, showError: this.showError}
  } else {
    delete errors.invalid_card
  }

  return errors
}

EditView.prototype.validateInput = function (e) {
  const inputValue = e.target.value
  if (inputValue) {
    const data = this.getFormData()
    let errors = {}
    switch (e.target.name) {
      case ASSIGNMENT_NAME_INPUT_NAME:
        errors = this._validateTitle(data, {})
        break
      case ALLOWED_EXTENSIONS_INPUT_NAME:
        errors = this._validateAllowedExtensions(data, {})
        break
      case POINTS_POSSIBLE_INPUT_NAME:
        errors = this._validatePointsPossible(data, {})
        break
      default:
        break
    }
    if (Object.keys(errors).length > 0) {
      this.showErrors(errors)
    } else {
      this.hideErrors(`${e.target.name}_errors`)
    }
  } else {
    this.hideErrors(`${e.target.name}_errors`)
  }
}

EditView.prototype._validateTitle = function (data, errors) {
  if (includes(this.model.frozenAttributes(), 'title')) {
    return errors
  }
  const max_name_length = 255
  if (!data.name || $.trim(data.name.toString()).length === 0) {
    errors.name = [
      {
        message: I18n.t('name_is_required', 'Name is required'),
      },
    ]
  } else if (data.name.length > max_name_length) {
    errors.name = [
      {
        message: I18n.t('Must be fewer than %{length} characters', {
          length: max_name_length + 1,
        }),
      },
    ]
  }
  return errors
}

EditView.prototype._validateSubmissionTypes = function (data, errors) {
  let annotatedDocumentUsageRights, ref, ref1
  if (data.submission_type === 'online' && data.submission_types.length === 0) {
    errors[ONLINE_SUBMISSION_CHECKBOXES_GROUP] = [
      {
        message: I18n.t(
          'at_least_one_submission_type',
          'Please choose at least one submission type',
        ),
      },
    ]
  } else if (
    !this.getAnnotatedDocument() &&
    ((ref = data.submission_types) != null ? ref.includes('student_annotation') : void 0)
  ) {
    errors['online_submission_types[student_annotation]'] = [
      {
        message: I18n.t('This submission type requires a file upload'),
      },
    ]
  } else if (
    this.getAnnotatedDocument() &&
    ((ref1 = data.submission_types) != null ? ref1.includes('student_annotation') : void 0) &&
    this.shouldRenderUsageRights()
  ) {
    annotatedDocumentUsageRights = this.getAnnotatedDocumentUsageRights()
    if (annotatedDocumentUsageRights.use_justification === 'choose') {
      errors[USAGE_RIGHTS_SELECT] = [
        {
          message: I18n.t('Identifying the usage rights is required'),
        },
      ]
      $(document).trigger('validateUsageRightsSelectedValue', {error: true})
    }
  }
  return errors
}

EditView.prototype._validateAllowedExtensions = function (data, errors) {
  const shouldValidate = data.allowed_extensions && includes(data.submission_types, 'online_upload')
  if (shouldValidate && data.allowed_extensions.length === 0) {
    errors.allowed_extensions = [
      {
        message: I18n.t('at_least_one_file_type', 'Please specify at least one allowed file type'),
      },
    ]
  } else if (shouldValidate && YAML.stringify(data.allowed_extensions)?.length > 255) {
    errors.allowed_extensions = [
      {
        message: I18n.t('allowed_extensions_max', 'Must be fewer than 256 characters'),
      },
    ]
  }
  return errors
}

EditView.prototype._validatePointsPossible = function (data, errors) {
  if (
    includes(this.model.frozenAttributes(), 'points_possible') ||
    data.grading_type === 'not_graded'
  ) {
    return errors
  }
  if ([undefined, '', null].includes(data.points_possible) || data.points_possible < 0) {
    errors.points_possible = [
      {
        message: I18n.t('points_possible_positive', 'Points value must be 0 or greater'),
      },
    ]
  } else if (typeof data.points_possible !== 'number' || isNaN(data.points_possible)) {
    errors.points_possible = [
      {
        message: I18n.t('points_possible_number', 'Points value must be a number'),
      },
    ]
  } else if (data.points_possible > 999999999) {
    errors.points_possible = [
      {
        message: I18n.t('points_possible_max', 'Points value must be 999999999 or less'),
      },
    ]
  }
  return errors
}

EditView.prototype._validateAllowedAttempts = function (data, errors) {
  if (!(typeof ENV !== 'undefined' && ENV !== null ? ENV.assignment_attempts_enabled : void 0)) {
    return errors
  }
  const value = parseInt(data.allowed_attempts, 10)

  let message
  if (isNaN(value) || !(value > 0 || value === -1)) {
    message = I18n.t('Number of attempts must be a number greater than 0')
  } else if (value > 100) {
    message = I18n.t('Number of attempts must be less than or equal to 100')
  }

  if (message) {
    errors.allowed_attempts = [{message}]
    $(document).trigger('validateAllowedAttempts', {error: true})
  }

  return errors
}

EditView.prototype.redirectAfterSave = function () {
  return (window.location = this.locationAfterSave(deparam()))
}

EditView.prototype.locationAfterSave = function (params) {
  if (returnToHelper.isValid(params.return_to)) {
    return params.return_to
  }
  try {
    queryClient.invalidateQueries({
      queryKey: ['assignment-self-assessment-settings', this.assignment.id],
      exact: false,
    })
  } catch (error) {
    console.error('Error invalidating query, error:', error)
  }

  return this.model.get('html_url')
}

EditView.prototype.redirectAfterCancel = function () {
  const location = this.locationAfterCancel(deparam())
  if (location) {
    return (window.location = location)
  }
}

EditView.prototype.locationAfterCancel = function (params) {
  if (returnToHelper.isValid(params.return_to)) {
    return params.return_to
  }
  if (ENV.CAN_CANCEL_TO && ENV.CAN_CANCEL_TO.includes(document.referrer)) {
    return document.referrer
  }
  if (ENV.CANCEL_TO != null) {
    return ENV.CANCEL_TO
  }
  return null
}

EditView.prototype.disableFields = function () {
  const ignoreFields = [
    '#overrides-wrapper *',
    '#submission_type_fields *',
    '#assignment_description',
    '#assignment_notify_of_update',
  ]
  const ignoreFilter = ignoreFields
    .map(function (field) {
      return 'not(' + field + ')'
    })
    .join(':')
  const self = this
  this.$el.find(':checkbox:' + ignoreFilter).each(function () {
    return self.disableCheckbox(
      $(this),
      I18n.t('Cannot be edited for assignments in closed grading periods'),
    )
  })
  this.$el.find(':radio:' + ignoreFilter).click(this.ignoreClickHandler)
  return this.$el.find('select:' + ignoreFilter).each(this.lockSelectValueHandler)
}

EditView.prototype.ignoreClickHandler = function (event) {
  event.preventDefault()
  return event.stopPropagation()
}

EditView.prototype.lockSelectValueHandler = function () {
  const lockedValue = this.value
  return $(this).change(function (event) {
    this.value = lockedValue
    return event.stopPropagation()
  })
}

EditView.prototype.renderAllowedAttempts = function () {
  const clearErrors = () => {
    $(document).trigger('validateAllowedAttempts', {error: false})
    this.hideErrors('allowed_attempts_errors')
  }
  if (!(typeof ENV !== 'undefined' && ENV !== null ? ENV.assignment_attempts_enabled : void 0)) {
    return
  }
  const props = {
    limited: this.model.get('allowed_attempts') > 0,
    attempts: this.model.get('allowed_attempts'),
    onHideErrors: clearErrors,
  }
  const element = React.createElement(AllowedAttemptsWithState, props)
  const container = document.querySelector('#allowed-attempts-target')
  this.allowedAttemptsRoot = syncRender(this.allowedAttemptsRoot, element, container)
}

export default EditView
