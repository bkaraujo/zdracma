# Module

Cada diretório é um módulo da aplicação

## dracma

O único binário: escolhe o modo `server`, `client` ou `standalone`. Os demais módulos são bibliotecas

## commons

Commons traz em si um conjunto de utilitário padrão para construção dos demais módulos

## Domain

O negócio da aplicação em Zig puro, usado por client e server

## Server

É um servidor HTTP de uma API REST/JSON que serve o negócio da aplicação

## Client

É a interface própria (renderizador em `gfx/`, widgets em `ui/`) que consome a API JSON