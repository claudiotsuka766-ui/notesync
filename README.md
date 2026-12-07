# NoteSync 1.1 — caderno digital para Android e Windows

Caderno com aparência de papel, escrita por teclado e por caneta/dedo, que funciona sem internet e sincroniza sozinho entre o celular e o PC.

## O que esta versão faz

| Recurso | Como funciona |
|---|---|
| Cadernos e páginas | Capas coloridas, páginas em formato A4 (pautado, quadriculado, pontilhado ou liso). |
| Texto + desenho na mesma página | Ferramentas Texto, Caneta, Marca-texto e Borracha; desfazer e refazer. |
| Caneta de verdade | Espessura pela pressão (canetas que informam pressão), botão/ponta de borracha da caneta e modo "só caneta" que ignora a palma da mão. |
| Offline primeiro | Tudo é salvo no aparelho a cada alteração (gravação atômica, com cópia de segurança). |
| Sincronização real | Em tempo real pelo Cloud Firestore. Alterações feitas sem internet sobem quando a conexão volta. |
| Conflitos sem perda | Se celular e PC editarem a mesma página ao mesmo tempo, as duas versões ficam guardadas; a do aparelho que chegou depois vira "cópia de conflito". |
| Conta | Cadastro, login, confirmação de e-mail e recuperação de senha (Firebase Authentication). |
| Senha por caderno | Conteúdo cifrado com AES-256-GCM (chave derivada da senha por PBKDF2-SHA256, 120 mil iterações). Nem o Firebase vê o texto. Bloqueia sozinho ao minimizar. |
| PDF fiel ao papel | Papel, texto e desenhos **em vetor** (nítidos em qualquer zoom). Texto longo ganha páginas de continuação. |
| Instaladores | APK para Android e instalador EXE para Windows, gerados automaticamente pelo GitHub. |

## Como obter os instaladores (sem instalar nada no PC)

O repositório já traz uma linha de produção (`.github/workflows/build.yml`) que, nos servidores gratuitos do GitHub, roda os testes, compila o APK e o programa do Windows e monta o instalador.

1. Crie uma conta em github.com e um repositório **privado** chamado `notesync`.
2. No PC, abra o repositório › **Add file › Upload files** e arraste **todo o conteúdo** desta pasta (inclusive a pasta `.github`). Confirme com **Commit changes**.
3. (Recomendado) Em **Settings › Secrets and variables › Actions**, cadastre a chave de assinatura Android (arquivo `LEIA-ME-CHAVE.txt` entregue à parte). Sem ela o APK funciona, mas cada versão nova exige desinstalar a anterior.
4. Abra a aba **Actions**: em cerca de 15 minutos aparecem os artefatos **NoteSync-Android** (APK) e **NoteSync-Windows** (instalador EXE).
5. Para publicar uma versão com link fixo: **Releases › Draft a new release**, crie a tag `v1.1.0` e publique. Os instaladores são anexados sozinhos.

> Windows: como o instalador não tem certificado pago de editor, o SmartScreen pode avisar. Clique em **Mais informações › Executar assim mesmo**.
> Android: permita "Instalar apps desconhecidos" para o navegador ou o gerenciador de arquivos.

## Ligar a nuvem

Siga `docs/GUIA-FIREBASE.md` (cerca de 10 minutos, plano gratuito, sem cartão). Há duas formas:

- **Colar no aplicativo:** Conta e sincronização › Configurar a nuvem › cole a configuração › reinicie. Não precisa recompilar.
- **Embutir no instalador:** cadastre os segredos `FIREBASE_CONFIG_ANDROID` e `FIREBASE_CONFIG_WINDOWS` no GitHub; os próximos instaladores já saem conectados.

## Desenvolvimento local (opcional)

```bash
flutter pub get
flutter test                      # testes automáticos
bash tool/prepare_android.sh      # gera android/ com os ajustes
flutter run                       # celular conectado por USB
pwsh tool/prepare_windows.ps1     # no Windows, gera windows/
flutter run -d windows
```

## Estrutura

```
lib/
  core/      modelos, banco local, sincronização, senhas, estado do app
  cloud/     Firebase: configuração, login, Firestore
  export/    PDF e entrega do arquivo
  ui/        telas (cadernos, páginas, editor, conta, nuvem)
test/        testes (inclui dois aparelhos simulados sincronizando)
firebase/    regras de segurança do Firestore
installer/   script do instalador Windows (Inno Setup)
tool/        preparação das plataformas Android e Windows
docs/        guia do Firebase e roteiro de testes
```

## Limites conhecidos

- Cada página aceita até ~900 KB na nuvem (limite do Firestore é 1 MiB por documento). Isso equivale a dezenas de milhares de pontos de caneta; o app avisa se passar.
- O PDF usa a fonte padrão Helvetica: acentos funcionam; emojis não aparecem.
- A cada abertura do app a lista de páginas é lida da nuvem; para uso pessoal fica muito abaixo da cota gratuita (50 mil leituras/dia).
- Esqueceu a senha de um caderno protegido? O conteúdo não pode ser recuperado — é o preço de a proteção ser real.
