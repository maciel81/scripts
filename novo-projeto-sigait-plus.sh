#!/usr/bin/env bash
#
# novo-projeto-sigait-plus.sh
# ---------------------------------------------------------------------------
# Cria um projeto Laravel novo "irmão" do sigait-plus: mesma pilha, mesma
# estrutura, mesma segurança (login local por username, troca obrigatória da
# senha padrão, Spatie Permission) e o mesmo consumo da API do pdsait
# (PdsaitClient). Pensado para o e-jari (julgamento da JARI), mas serve para
# qualquer módulo novo do SIGAIT.
#
# O que é REAPROVEITADO (copiado do sigait-plus, nas versões travadas do
# composer.lock/package-lock.json — é isso que mantém os dois projetos
# "andando juntos" nas versões dos pacotes):
#   - Autenticação: Livewire Auth (Login, ChangePassword, ForcePasswordChange),
#     EnsurePasswordChanged, model User, migrations de users/cache/jobs/
#     permission, config de auth/permission/users, testes de Feature/Auth.
#   - Testes unitários: tests/Unit/ExampleTest e o teste do PdsaitClient.
#   - Consumo da API: app/Services/Pdsait (PdsaitClient + exceptions),
#     config/services.php (PDSAIT_BASE_URL/TOKEN/TIMEOUT).
#   - Layout: Bootstrap 5 + SCSS + identidade visual do DER-RJ, layout guest,
#     componentes Blade, SweetAlert (toast).
#   - Infra: compose.yaml, docker/, CI (.github), phpunit.xml, vite.config.js.
#
# O que é DIFERENTE (de propósito):
#   - SEM sidebar: o menu fica na navbar (layouts/app e navbar reescritos).
#   - SEM código de domínio do sigait-plus (Autuacao, Financeiro, Movimentos,
#     Protocolo, Publicacao, Users, Jari, Admin).
#   - SEM dompdf, horizon, pulse e telescope (use KEEP_PACKAGES para manter).
#
# COMO USAR
#   ./novo-projeto-sigait-plus.sh <diretorio-destino> [nome-do-app] [titulo]
#   ex.: ./novo-projeto-sigait-plus.sh /media/STORAGE/Code/multas/e-jari e-jari "e-JARI"
#
# VARIÁVEIS (opcionais)
#   ORIGEM         projeto de origem   (padrão: ../multas/sigait-plus a partir deste script)
#   KEEP_PACKAGES  pacotes que NÃO devem ser removidos, separados por espaço
#                  (ex.: KEEP_PACKAGES="laravel/horizon")
#
# Não roda git init/commit/push e não toca na origem. Aborta se o destino
# existir e não estiver vazio.
# ---------------------------------------------------------------------------
set -euo pipefail

ORIGEM="${ORIGEM:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/multas/sigait-plus}"
DESTINO="${1:-}"
NOME="${2:-}"
TITULO="${3:-}"

erro() { echo "ERRO: $*" >&2; exit 1; }
info() { echo "==> $*"; }

[[ -n "$DESTINO" ]] || erro "uso: $0 <diretorio-destino> [nome-do-app] [titulo]"
[[ -f "$ORIGEM/artisan" ]] || erro "origem inválida (sem artisan): $ORIGEM"
for cmd in rsync jq composer php sed; do
    command -v "$cmd" >/dev/null || erro "comando necessário não encontrado: $cmd"
done
if [[ -e "$DESTINO" && -n "$(ls -A "$DESTINO" 2>/dev/null)" ]]; then
    erro "destino já existe e não está vazio: $DESTINO"
fi

NOME="${NOME:-$(basename "$DESTINO")}"
TITULO="${TITULO:-$NOME}"
NOME_BANCO_TESTE="testing_$(echo "$NOME" | tr '-' '_')"

mkdir -p "$DESTINO"
DESTINO="$(cd "$DESTINO" && pwd)"

# --- 1. Cópia (lista branca: só o que é infraestrutura, auth, API e layout) ---
info "Copiando arquivos de $ORIGEM"

ITENS=(
    artisan
    composer.json composer.lock package.json package-lock.json
    vite.config.js phpunit.xml pint.json
    compose.yaml docker-compose.override.yml docker
    .editorconfig .gitattributes .gitignore .env.example
    .github
    bootstrap/app.php bootstrap/providers.php
    config/app.php config/auth.php config/cache.php config/database.php
    config/filesystems.php config/livewire.php config/livewire-alert.php
    config/logging.php config/mail.php config/permission.php config/queue.php
    config/services.php config/session.php config/users.php
    app/Attributes
    app/Enums/Concerns app/Enums/MotivoBloqueioProtocolo.php
    app/Http/Controllers/Controller.php
    app/Http/Middleware/EnsurePasswordChanged.php
    app/Livewire/Auth
    app/Livewire/Home.php
    app/Models/User.php
    app/Services/Pdsait/PdsaitClient.php
    app/Services/Pdsait/Exceptions
    database/migrations/0001_01_01_000000_create_users_table.php
    database/migrations/0001_01_01_000001_create_cache_table.php
    database/migrations/0001_01_01_000002_create_jobs_table.php
    database/migrations/2026_08_13_154743_create_permission_tables.php
    database/factories/UserFactory.php
    lang
    public
    resources/sass resources/js
    resources/views/layouts/guest.blade.php
    resources/views/components
    resources/views/livewire/auth
    resources/views/livewire/home.blade.php
    routes/console.php
    tests/TestCase.php
    tests/Feature/Auth
    tests/Unit/ExampleTest.php
    tests/Unit/Services/Pdsait/PdsaitClientTest.php
)

for item in "${ITENS[@]}"; do
    if [[ -e "$ORIGEM/$item" ]]; then
        (cd "$ORIGEM" && rsync -aR --exclude='node_modules' --exclude='vendor' "$item" "$DESTINO/")
    else
        echo "    (aviso) não existe na origem, ignorado: $item"
    fi
done

# .gitignore internos (storage, bootstrap/cache, database): sem eles o projeto novo
# commita views compiladas, cache do bootstrap, logs e o banco SQLite.
(cd "$ORIGEM" && find storage bootstrap/cache database -name .gitignore -print0 \
    | rsync -aR --from0 --files-from=- . "$DESTINO/")

# Componentes do sidebar não são usados aqui.
rm -f "$DESTINO"/resources/views/components/sidebar*.blade.php
# Imagens de assinatura/domínio do sigait-plus não pertencem ao projeto novo.
rm -f "$DESTINO/public/images/assinatura_autoridade.png"
mkdir -p "$DESTINO"/{storage/app/public,storage/framework/{cache,sessions,views},storage/logs,bootstrap/cache,database/seeders}

cd "$DESTINO"

# --- 2. Ajustes de nome ---
info "Ajustando nome do projeto ($NOME)"
tmp="$(mktemp)"
jq --arg n "der-rj/$NOME" --arg d "$TITULO (módulo do SIGAIT, consome o pdsait)" \
    '.name=$n | .description=$d' composer.json >"$tmp" && mv "$tmp" composer.json
jq --arg n "$NOME" '.name=$n' package.json >"$tmp" && mv "$tmp" package.json

sed -i \
    -e "s|^APP_NAME=.*|APP_NAME=\"$NOME\"|" \
    -e "s|^DB_DATABASE=.*|DB_DATABASE=scm|" \
    .env.example
grep -q '^APP_TITLE=' .env.example && sed -i "s|^APP_TITLE=.*|APP_TITLE=\"$TITULO\"|" .env.example
sed -i "s/testing_sigait_plus/$NOME_BANCO_TESTE/g" .github/workflows/ci.yml phpunit.xml 2>/dev/null || true
# Pulse/Telescope removidos: tira as variáveis de teste correspondentes.
sed -i '/PULSE_\|TELESCOPE_/d' phpunit.xml

# PdsaitClient: remove a referência a um job que só existe no sigait-plus.
sed -i \
    -e '/^use App\\Jobs\\Publicacao\\GerarEditalNaiJob;$/d' \
    -e 's/{@see GerarEditalNaiJob}/(ex.: um job)/' \
    app/Services/Pdsait/PdsaitClient.php

# --- 3. Arquivos reescritos (sem sidebar, sem domínio do sigait-plus) ---
info "Gerando navbar, layout, rotas e provider"

cat >bootstrap/providers.php <<'PHP'
<?php

use App\Providers\AppServiceProvider;

return [
    AppServiceProvider::class,
];
PHP

mkdir -p app/Providers
cat >app/Providers/AppServiceProvider.php <<'PHP'
<?php

namespace App\Providers;

use Illuminate\Pagination\Paginator;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        //
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        Paginator::useBootstrapFive();
    }
}
PHP

cat >routes/web.php <<'PHP'
<?php

use App\Http\Middleware\EnsurePasswordChanged;
use App\Livewire\Auth\ChangePassword;
use App\Livewire\Auth\ForcePasswordChange;
use App\Livewire\Auth\Login;
use App\Livewire\Home;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Route;

Route::get('/login', Login::class)->middleware('guest')->name('login');

Route::post('/logout', function () {
    Auth::logout();

    request()->session()->invalidate();
    request()->session()->regenerateToken();

    return redirect()->route('login');
})->middleware('auth')->name('logout');

// Sem middleware de auth: alcançável tanto por quem ainda não autenticou de verdade (primeiro
// acesso, ver Login::authenticate) quanto por uma sessão já ativa cuja senha foi resetada
// (EnsurePasswordChanged) — ForcePasswordChange::mount() resolve os dois casos.
Route::get('/password/change', ForcePasswordChange::class)->name('password.change');

Route::middleware(['auth', EnsurePasswordChanged::class])->group(function () {
    Route::get('/', Home::class)->name('home');

    Route::get('/password', ChangePassword::class)->name('password.edit');
});
PHP

cat >database/seeders/DatabaseSeeder.php <<'PHP'
<?php

namespace Database\Seeders;

use Illuminate\Database\Seeder;

class DatabaseSeeder extends Seeder
{
    /**
     * Os usuários vêm do banco compartilhado (`scm`); nada a semear por padrão.
     */
    public function run(): void
    {
        //
    }
}
PHP

cat >resources/views/layouts/app.blade.php <<'BLADE'
<!DOCTYPE html>
<html lang="{{ str_replace('_', '-', app()->getLocale()) }}">
    <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">

        <title>{{ $appName ?? config('app.name') }} - {{ $appTitle ?? config('app.title') }}</title>

        @vite(['resources/sass/app.scss', 'resources/js/app.js'])

        @livewireStyles
    </head>
    <body>

        <header>
            <x-navbar/>
        </header>

        <main>
            <div class="container-fluid pb-1 top-0">
                {{ $slot }}
            </div>
        </main>

        @livewireScripts

    </body>
</html>
BLADE

# Navbar com o menu embutido (sem sidebar). Novos itens: adicionar <li class="nav-item"> em #navbarMenu.
cat >resources/views/components/navbar.blade.php <<'BLADE'
<nav class="navbar navbar-expand-md bg-gradient-green text-white mb-4" data-bs-theme="dark">
    <div class="container-fluid">
        <a class="navbar-brand" href="{{ route('home') }}" wire:navigate>
            <img src="{{ asset('images/logo-der-slogan-nh.png') }}"
                 class="logo-icon"
                 alt="DER-RJ">
        </a>

        <span class="app-title ms-2 ms-md-3 d-none d-xl-inline">{{ config('app.title') }}</span>
        <span class="app-title ms-2 ms-md-3 d-inline d-xl-none">{{ config('app.name') }}</span>

        <button class="navbar-toggler"
                type="button"
                data-bs-toggle="collapse"
                data-bs-target="#navbarContent"
                aria-controls="navbarContent"
                aria-expanded="false"
                aria-label="Menu">
            <span class="navbar-toggler-icon"></span>
        </button>

        <div class="collapse navbar-collapse" id="navbarContent">
            {{-- Menu da aplicação: um <li class="nav-item"> por tela. --}}
            <ul class="navbar-nav me-auto ms-md-4" id="navbarMenu">
                <li class="nav-item">
                    <a class="nav-link {{ request()->routeIs('home') ? 'active' : '' }}"
                       href="{{ route('home') }}"
                       wire:navigate>
                        <i class="bi bi-house me-1"></i> Início
                    </a>
                </li>
            </ul>

            <ul class="navbar-nav align-items-md-center" data-bs-theme="light">
                <li class="nav-item dropdown">
                    <a class="nav-link dropdown-toggle text-white"
                       href="#"
                       id="navbarPerfil"
                       role="button"
                       data-bs-toggle="dropdown">
                        <i class="bi bi-person-circle me-1"></i>
                        {{ Auth::user()->username }}
                    </a>
                    <ul class="dropdown-menu dropdown-menu-end" aria-labelledby="navbarPerfil">
                        <li>
                            <a class="dropdown-item disabled">
                                {{ Auth::user()->name }}
                            </a>
                        </li>
                        <li><hr class="dropdown-divider"></li>
                        <li>
                            <a class="dropdown-item" href="{{ route('password.edit') }}" wire:navigate>
                                Trocar Senha
                            </a>
                        </li>
                        <li><hr class="dropdown-divider"></li>
                        <li>
                            <form method="POST" action="{{ route('logout') }}">
                                @csrf
                                <a class="dropdown-item"
                                   href="#"
                                   onclick="event.preventDefault(); this.closest('form').submit();">
                                    Sair
                                </a>
                            </form>
                        </li>
                    </ul>
                </li>
            </ul>
        </div>
    </div>
</nav>
BLADE

sed -i 's/Use o menu lateral para navegar/Use o menu superior para navegar/' resources/views/livewire/home.blade.php

# --- 4. Dependências: remove o que o projeto novo não usa, sem subir versões ---
REMOVER_PROD=(barryvdh/laravel-dompdf laravel/horizon laravel/pulse)
REMOVER_DEV=(laravel/telescope)

filtrar() {
    local -a saida=()
    local p k
    for p in "$@"; do
        [[ " ${KEEP_PACKAGES:-} " == *" $p "* ]] && continue
        saida+=("$p")
    done
    echo "${saida[*]:-}"
}

info "Removendo pacotes não usados (composer.lock preservado, sem atualizar o resto)"
prod="$(filtrar "${REMOVER_PROD[@]}")"
dev="$(filtrar "${REMOVER_DEV[@]}")"
# shellcheck disable=SC2086
[[ -n "$prod" ]] && composer remove $prod --no-install --no-scripts --no-interaction --ignore-platform-reqs
# shellcheck disable=SC2086
[[ -n "$dev" ]] && composer remove --dev $dev --no-install --no-scripts --no-interaction --ignore-platform-reqs

# Remove configs dos pacotes retirados, se não foram mantidos.
[[ " ${KEEP_PACKAGES:-} " == *" laravel/horizon "* ]] || rm -f config/horizon.php
[[ " ${KEEP_PACKAGES:-} " == *" laravel/pulse "* ]] || rm -f config/pulse.php
[[ " ${KEEP_PACKAGES:-} " == *" laravel/telescope "* ]] || rm -f config/telescope.php

cat <<EOF

Projeto '$NOME' criado em: $DESTINO

Próximos passos (a partir de $DESTINO):
  1. git init -b main && git add -A && git commit -m "Esqueleto baseado no sigait-plus"
  2. cp .env.example .env  e preencher DB_*, PDSAIT_BASE_URL, PDSAIT_TOKEN
     (token próprio: no pdsait, 'sistema:emitir-token $NOME --ability=...' só com o necessário)
  3. composer install && npm install   (ou pelo Sail: vendor/bin/sail composer install ...)
  4. php artisan key:generate && vendor/bin/sail artisan test --compact tests/Feature/Auth
  5. Ajustar compose.yaml (nome do serviço, portas, domínio Traefik) para não colidir com o sigait-plus.
  6. Escrever CLAUDE.md/.ai/rules do projeto novo (nada disso é copiado de propósito).

Atenção: o model User aponta para a tabela 'users' do banco compartilhado (scm), como no
sigait-plus. Confirme se o novo sistema deve mesmo ler esse banco direto para o login.
EOF
