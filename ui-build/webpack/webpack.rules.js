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

const {resolve} = require('path')
const {canvasDir} = require('../params')

// inline global and module CSS into JS using style-loader and css-loader
// https://rspack.dev/guide/tech/css
exports.css = {
  test: /\.css$/i,
  oneOf: [
    {
      test: /\.module\.css$/i,
      use: [
        'style-loader',
        {
          loader: 'css-loader',
          options: {
            // https://rspack.dev/config/module
            modules: {
              // customizes class names for easier debugging by preserving the local name and adding
              // a shortened 5-character hash, improving readability while keeping names unique;
              // the default output is more complex (e.g. _1Aa3laeKiSGA1j6c1SlITH), whereas this
              // change produces a simpler, easier-to-debug name (e.g. pageWrapper__1Aa3l)
              localIdentName: '[local]__[hash:base64:5]',
            },
          },
        },
      ],
    },
    {
      use: ['style-loader', 'css-loader'],
    },
  ],
  type: 'javascript/auto',
}

exports.images = {
  test: /\.(png|jpe?g|svg|gif)$/i,
  type: 'asset/resource',
}

exports.fonts = {
  test: /\.(woff(2)?|otf|ttf|eot)(\?v=[0-9]\.[0-9]\.[0-9])?$/,
  type: 'asset/resource',
}

const browserTargets = {
  browsers: 'last 2 versions',
}

exports.swc = [
  {
    test: /\.(j|t)s$/,
    include: resolve(canvasDir, 'ui'),
    exclude: /(node_modules)/,
    use: {
      loader: 'builtin:swc-loader',
      options: {
        sourceMaps: true,
        jsc: {
          externalHelpers: true,
          parser: {
            syntax: 'typescript',
          },
        },
        env: {
          targets: browserTargets,
        },
      },
    },
  },
  {
    test: /\.(j|t)sx$/,
    include: resolve(canvasDir, 'ui'),
    exclude: /(node_modules)/,
    use: {
      loader: 'builtin:swc-loader',
      options: {
        sourceMaps: true,
        jsc: {
          externalHelpers: true,
          parser: {
            syntax: 'typescript',
            tsx: true,
          },
          transform: {
            react: {
              runtime: 'automatic',
              development: process.env.NODE_ENV === 'development',
              refresh: process.env.NODE_ENV === 'development',
            },
          },
        },
        env: {
          targets: browserTargets,
        },
      },
    },
  },
]

exports.handlebars = {
  test: /\.handlebars$/,
  include: resolve(canvasDir, 'ui'),
  use: [
    {
      loader: require.resolve('./i18nLinerHandlebars'),
      options: {
        // brandable_css assets are not available in test
        injectBrandableStylesheet: process.env.NODE_ENV !== 'test',
      },
    },
  ],
}

exports.graphql = {
  test: /\.graphql$/,
  type: 'asset/source',
}
