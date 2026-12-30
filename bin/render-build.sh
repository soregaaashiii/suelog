#!/usr/bin/env bash
set -o errexit

bundle install

RAILS_ENV=production SECRET_KEY_BASE=dummy bundle exec rails assets:precompile
RAILS_ENV=production bundle exec rails assets:clean

RAILS_ENV=production bundle exec rails db:migrate
RAILS_ENV=production bundle exec rails search_masters:prepare

RAILS_ENV=production bundle exec rails seo:refresh
