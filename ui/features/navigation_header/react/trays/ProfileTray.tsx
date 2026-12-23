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

import {useScope as createI18nScope} from '@canvas/i18n'
import React from 'react'
import {Text} from '@instructure/ui-text'
import {List} from '@instructure/ui-list'
import {Heading} from '@instructure/ui-heading'
import {Avatar} from '@instructure/ui-avatar'
import {Spinner} from '@instructure/ui-spinner'
import {Link} from '@instructure/ui-link'
import {View} from '@instructure/ui-view'
import {IconExternalLinkLine} from '@instructure/ui-icons'
import LogoutButton from '../LogoutButton'
import HighContrastModeToggle from './HighContrastModeToggle'
import DyslexicFontToggle from './UseDyslexicFontToggle'
import profileQuery from '../queries/profileQuery'
import type {ProfileTab} from '../../../../api.d'
import {useQuery} from '@tanstack/react-query'
import {sessionStoragePersister} from '@canvas/query'

const I18n = createI18nScope('ProfileTray')

function ProfileTabLink({id, html_url, label, type}: ProfileTab) {
  const isNavMenuLink = type === 'external' && id?.startsWith('nav_menu_link_')
  const target = isNavMenuLink || html_url.includes('display=borderless') ? '_blank' : undefined
  return (
    <View className={`profile-tab-${id}`} as="div" margin="small 0">
      <Link isWithinText={false} href={html_url} target={target}>
        {label}
        {isNavMenuLink && <IconExternalLinkLine size="x-small" style={{paddingLeft: '0.3em'}} />}
      </Link>
    </View>
  )
}

export default function ProfileTray() {
  const {
    data: profileTabs,
    isLoading,
    isSuccess,
  } = useQuery<ProfileTab[], Error>({
    queryKey: ['profile'],
    queryFn: profileQuery,
    persister: sessionStoragePersister.persisterFn,
  })

  const userDisplayName = window.ENV.current_user.display_name
  const userPronouns = window.ENV.current_user.pronouns
  const userAvatarURL = window.ENV.current_user.avatar_is_fallback
    ? ''
    : window.ENV.current_user.avatar_image_url

  // Check if we have any accessibility settings to show
  const hasAccessibilitySettings = true // High contrast is always available
  const hasDyslexicFont = 'use_dyslexic_font' in window.ENV

  return (
    <View as="div" padding="medium">
      <View textAlign="center">
        <Avatar
          name={userDisplayName}
          src={userAvatarURL}
          alt={I18n.t('User profile picture')}
          size="x-large"
          display="block"
          margin="auto"
          data-fs-exclude={true}
        />
        <div style={{wordBreak: 'break-word'}}>
          <Heading level="h3" as="h2">
            {userDisplayName}
            {userPronouns && (
              <Text size="large" fontStyle="italic">
                &nbsp;({userPronouns})
              </Text>
            )}
          </Heading>
        </div>
        <LogoutButton size="small" margin="medium 0 x-small 0" />
      </View>
      <hr role="presentation" />
      <List isUnstyled={true} margin="none" itemSpacing="small">
        {isLoading && (
          <List.Item key="loading">
            <div style={{textAlign: 'center'}}>
              <Spinner margin="medium" renderTitle="Loading" />
            </div>
          </List.Item>
        )}
        {isSuccess &&
          profileTabs.map(tab => (
            <List.Item key={tab.id}>
              <ProfileTabLink {...tab} />
            </List.Item>
          ))}
      </List>

      {hasAccessibilitySettings && (
        <>
          <hr role="presentation" />
          <Heading level="h3" as="h3" margin="small 0">
            {I18n.t('Accessibility Settings')}
          </Heading>
          <HighContrastModeToggle />
          {hasDyslexicFont && <DyslexicFontToggle />}
        </>
      )}
    </View>
  )
}
