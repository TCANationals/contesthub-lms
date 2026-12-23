/*
 * Copyright (C) 2019 - present Instructure, Inc.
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

import React from 'react'

import {Button} from '@instructure/ui-buttons'
import {View} from '@instructure/ui-view'
import {Text} from '@instructure/ui-text'
import {Spinner} from '@instructure/ui-spinner'
import type {canvasErrorPageTranslations} from '@canvas/error-page-utils'

import ErrorTextInputForm from './ErrorTextInputForm'
import ErrorPageHeader from './ErrorPageHeader'
import {Flex, FlexItem} from '@instructure/ui-flex'

export {NotFoundPage} from './NotFoundPage'

export type ErrorReport = {
  subject: string
  category: string
  message: string
  url: string
  comments: string
  email: string
  backtrace?: string
}

type Props = {
  imageUrl: string
  errorSubject?: string
  errorCategory?: string
  errorMessage?: string
  stack?: string
  showDevError?: boolean
  translations: typeof canvasErrorPageTranslations
  onReportError: (report: ErrorReport) => Promise<{logged: boolean}>
}

type State = {
  showingCommentBox: boolean
  commentPosted: boolean
  commentPostError: boolean
  submitLoading: boolean
  email: string
  textAreaComment: string
}

export class GenericErrorPage extends React.Component<Props, State> {
  state: State = {
    showingCommentBox: false,
    commentPosted: false,
    commentPostError: false,
    submitLoading: false,
    email: '',
    textAreaComment: '',
  }

  handleOpenCommentBox = () => {
    // Only allow user to post a comment once
    this.setState({showingCommentBox: true})
  }

  handleChangeCommentBox = (event: React.ChangeEvent<HTMLTextAreaElement>) => {
    this.setState({textAreaComment: event.target.value})
  }

  handleChangeEmail = (event: React.ChangeEvent<HTMLInputElement>) => {
    this.setState({email: event.target.value})
  }

  handleSubmitErrorReport = async () => {
    this.setState({submitLoading: true, showingCommentBox: false})
    try {
      const {logged} = await this.props.onReportError({
        subject: this.props.errorSubject ?? 'No Error Subject',
        category: this.props.errorCategory ?? 'No Error Category',
        message: this.props.errorMessage ?? 'No Error Message',
        url: window.location.href,
        comments: this.state.textAreaComment,
        email: this.state.email,
        backtrace: this.props.stack,
      })
      this.setState({commentPosted: true, commentPostError: !logged, submitLoading: false})
    } catch {
      this.setState({commentPosted: true, commentPostError: true, submitLoading: false})
    }
  }

  render() {
    const {translations, showDevError = process.env.NODE_ENV === 'development'} = this.props
    return (
      <View
        as="div"
        width="100%"
        height="100%"
        margin="large auto"
        textAlign="center"
        display="block"
      >
        <ErrorPageHeader imageUrl={this.props.imageUrl} title={translations.somethingBroke()} />
        <View margin="small" display="block">
          <Flex justifyItems="center">
            <FlexItem>
              {showDevError && (
                <pre style={{textAlign: 'left'}}>{this.props.errorMessage ?? 'No Error Message'}</pre>
              )}
            </FlexItem>
          </Flex>
          {!this.state.commentPosted && !this.state.submitLoading && (
            <>
              <View margin="small" display="block">
                <Text>{translations.helpUsImprove()}</Text>
              </View>
              <View margin="small" display="block">
                <Button margin="0" color="primary" onClick={this.handleOpenCommentBox}>
                  {translations.reportIssue()}
                </Button>
              </View>
            </>
          )}
          {this.state.showingCommentBox && (
            <ErrorTextInputForm
              translations={translations}
              textAreaComment={this.state.textAreaComment}
              email={this.state.email}
              handleChangeCommentBox={this.handleChangeCommentBox}
              handleChangeEmail={this.handleChangeEmail}
              handleSubmitErrorReport={this.handleSubmitErrorReport}
            />
          )}
          {this.state.submitLoading && (
            <Spinner renderTitle={translations.loading()} margin="0 0 0 medium" />
          )}
          {this.state.commentPosted && this.state.commentPostError && (
            <View display="block" data-testid="generic-error-comments-submitted">
              <Text color="danger" margin="x-small">
                {translations.commentFailed()}
              </Text>
            </View>
          )}
          {this.state.commentPosted && !this.state.commentPostError && (
            <View display="block" data-testid="generic-error-comments-submitted">
              <Text margin="x-small">{translations.commentSubmitted()}</Text>
            </View>
          )}
        </View>
      </View>
    )
  }
}
