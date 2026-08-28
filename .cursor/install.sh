#!/usr/bin/env bash
#
# Idempotent dev-environment bootstrap for the peinhu/aetherupload-laravel package.
#
# AetherUpload-Laravel is a Laravel 5.1~5.4 *package* (library), not a standalone
# app. To actually run and exercise it we provision a compatible PHP/Composer/Redis
# toolchain and scaffold a Laravel 5.4 host application that consumes this package
# through a local Composer "path" repository (symlinked), so edits to src/ here are
# reflected live in the running app.
#
# Safe to run repeatedly.

set -euo pipefail

PHP_VERSION="7.4"
REPO_DIR="${REPO_DIR:-/workspace}"
HOST_APP="${HOST_APP:-$HOME/host-app}"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

# ---------------------------------------------------------------------------
# 1. System toolchain: PHP 7.4 (via ondrej PPA), Composer, Redis
# ---------------------------------------------------------------------------
if ! command -v php >/dev/null 2>&1 || ! php -v 2>/dev/null | grep -q "PHP ${PHP_VERSION}"; then
  log "Installing PHP ${PHP_VERSION}, extensions, and Redis"
  export DEBIAN_FRONTEND=noninteractive
  sudo apt-get update -y
  sudo apt-get install -y software-properties-common
  sudo add-apt-repository -y ppa:ondrej/php
  sudo apt-get update -y
  sudo apt-get install -y \
    "php${PHP_VERSION}-cli" \
    "php${PHP_VERSION}-mbstring" \
    "php${PHP_VERSION}-xml" \
    "php${PHP_VERSION}-curl" \
    "php${PHP_VERSION}-zip" \
    "php${PHP_VERSION}-sqlite3" \
    "php${PHP_VERSION}-gd" \
    "php${PHP_VERSION}-bcmath" \
    "php${PHP_VERSION}-redis" \
    unzip redis-server
  # Make 7.4 the default php if alternatives exist
  sudo update-alternatives --set php "/usr/bin/php${PHP_VERSION}" 2>/dev/null || true
else
  log "PHP ${PHP_VERSION} already installed"
fi

if ! command -v composer >/dev/null 2>&1; then
  log "Installing Composer"
  curl -sS https://getcomposer.org/installer -o /tmp/composer-setup.php
  sudo php /tmp/composer-setup.php --install-dir=/usr/local/bin --filename=composer
  rm -f /tmp/composer-setup.php
else
  log "Composer already installed"
fi

# ---------------------------------------------------------------------------
# 2. Scaffold the Laravel 5.4 host application (once)
# ---------------------------------------------------------------------------
if [ ! -f "${HOST_APP}/artisan" ]; then
  log "Creating Laravel 5.4 host app at ${HOST_APP}"
  # --no-install/--no-scripts: old Laravel 5.4 deps trip Composer 2's advisory
  # blocker and plugin allow-list, and the post-create scripts need vendor/ to
  # exist. So fetch files only first, then configure, then install (with scripts).
  composer create-project "laravel/laravel:5.4.*" "${HOST_APP}" --prefer-dist --no-interaction --no-install --no-scripts

  pushd "${HOST_APP}" >/dev/null
    composer config --no-plugins policy.advisories.block false
    composer config --no-plugins allow-plugins true
    composer install --no-interaction
    [ -f .env ] || cp .env.example .env
    php artisan key:generate
  popd >/dev/null
else
  log "Host app already present at ${HOST_APP}"
fi

# ---------------------------------------------------------------------------
# 3. Wire this package into the host app via a local path repository
# ---------------------------------------------------------------------------
pushd "${HOST_APP}" >/dev/null
  log "Linking package from ${REPO_DIR} into host app"
  composer config repositories.aetherupload path "${REPO_DIR}"
  composer require "peinhu/aetherupload-laravel:dev-master" --no-interaction
  # predis powers the optional Redis-backed instant-upload (秒传) feature
  composer require "predis/predis:^1.1" --no-interaction

  # Register the service provider (idempotent)
  if ! grep -q "Peinhu\\\\AetherUpload\\\\AetherUploadServiceProvider" config/app.php; then
    log "Registering AetherUploadServiceProvider"
    php -r '
      $f = "config/app.php";
      $c = file_get_contents($f);
      $needle = "App\\Providers\\RouteServiceProvider::class,";
      $add = $needle . "\n\n        Peinhu\\AetherUpload\\AetherUploadServiceProvider::class,";
      $c = preg_replace("/" . preg_quote($needle, "/") . "/", $add, $c, 1);
      file_put_contents($f, $c);
    '
  fi

  log "Publishing package assets, config, and upload directories"
  php artisan aetherupload:publish
  chmod -R 775 storage bootstrap/cache
  chmod -R 755 storage/app/aetherupload
  php artisan config:clear
popd >/dev/null

log "Install complete. Host app: ${HOST_APP}  (package symlinked from ${REPO_DIR})"
