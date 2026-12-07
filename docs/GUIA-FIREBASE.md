# Guia: nuvem gratuita do NoteSync (Firebase)

O NoteSync usa um projeto Firebase **seu**. O plano gratuito (Spark) não pede cartão e, para cadernos pessoais, sobra:

| Item | Cota gratuita do Cloud Firestore |
|---|---|
| Dados guardados | 1 GiB |
| Leituras | 50.000 por dia |
| Gravações | 20.000 por dia |
| Exclusões | 20.000 por dia |

Login por e-mail e senha também é gratuito. O NoteSync **não** usa o Cloud Storage do Firebase (que em projetos novos exige plano pago); desenhos são guardados de forma compacta dentro do Firestore.

## 1. Criar o projeto
1. Acesse console.firebase.google.com e clique em **Criar projeto**. Nome: `notesync`. O Google Analytics pode ficar desativado.

## 2. Ativar login por e-mail
1. Menu **Criação › Authentication › Vamos começar**.
2. Aba **Método de login › E-mail/senha › Ativar › Salvar**.
3. (Opcional) Em **Modelos**, ajuste o idioma dos e-mails para português.

## 3. Criar o banco
1. **Criação › Firestore Database › Criar banco de dados**.
2. Escolha **modo de produção** e o local `southamerica-east1 (São Paulo)`.
3. Aba **Regras**: apague o conteúdo e cole o arquivo `firebase/firestore.rules` deste projeto. Clique em **Publicar**.

## 4. Registrar os aplicativos
**Windows (app da Web):**
1. Página inicial do projeto › ícone **`</>`** (Web). Apelido: `NoteSync Windows`. Não marque Hosting.
2. Copie o bloco `const firebaseConfig = { ... }` que aparece.

**Android:**
1. Página inicial › **Adicionar app › Android**.
2. Nome do pacote: `com.otsuka.notesync` (exatamente assim).
3. Baixe o `google-services.json`. Abra com qualquer editor de texto e copie todo o conteúdo.

## 5. Conectar o NoteSync
Escolha uma forma:

- **No próprio app:** Conta e sincronização › **Configurar a nuvem** › cole (no PC, o bloco `firebaseConfig`; no celular, o `google-services.json`) › **Salvar** › feche e abra o NoteSync.
  Dica: depois de configurar um aparelho, use **Copiar configuração para outro aparelho** e cole no outro.
- **Dentro do instalador:** no GitHub, **Settings › Secrets and variables › Actions**, crie `FIREBASE_CONFIG_WINDOWS` (bloco `firebaseConfig`) e `FIREBASE_CONFIG_ANDROID` (conteúdo do `google-services.json`). Rode o workflow de novo.

## 6. Criar a conta e sincronizar
1. No celular: Conta e sincronização › **Criar conta**. Confirme o e-mail pelo link recebido.
2. No PC: **Entrar** com o mesmo e-mail e senha.
3. Os cadernos criados antes da conta são levados para ela automaticamente.

## Segurança
- As chaves do `firebaseConfig` são identificadores públicos; quem protege os dados são as **regras** publicadas no passo 3 (cada usuário só acessa a própria pasta).
- Cadernos com senha chegam à nuvem já cifrados.
- Para acompanhar o consumo: console › Firestore › aba **Uso**.
