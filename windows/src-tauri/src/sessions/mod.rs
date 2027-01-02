// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! The pure half of the Sessions section: what Claude Code's registry,
//! transcripts and hooks say, and the rules that join them into the state
//! the island shows. Nothing here touches files, clocks or threads; times are
//! passed in as epoch seconds, so every rule can be tested. The service that
//! reads the files and serves the hooks lives beside it.

// The service and the UI that call these land separately.
#![allow(dead_code)]

pub mod accounts;
pub mod agent_colors;
pub mod aider;
pub mod apart;
pub mod attachments;
pub mod auto_mode;
pub mod background;
pub mod batch_log;
pub mod claude_desktop;
pub mod cline;
pub mod codebuddy;
pub mod codex;
pub mod commandcode;
pub mod containers;
pub mod deepseek;
pub mod droid;
pub mod engine;
pub mod file_diff;
pub mod finish;
pub mod goose;
pub mod grok;
pub mod handoff;
pub mod hermes;
pub mod hook_agents;
pub mod hook_message;
pub mod inspection;
pub mod kilo;
pub mod kilo_config;
pub mod kimi;
pub mod kiro;
pub mod limit_resume;
pub mod mimo;
pub mod minimax;
pub mod models;
pub mod ohmypi;
pub mod openclaw;
pub mod phone_hint;
pub mod pictures;
pub mod plan_modes;
pub mod qoder;
pub mod quiet;
pub mod qwen;
pub mod recent;
pub mod registry;
pub mod remote;
pub mod risk;
pub mod rules;
pub mod running;
pub mod safe_commands;
pub mod sample;
pub mod scheduled;
pub mod sentence;
pub mod sentence_ask;
pub mod service;
pub mod teams;
pub mod terminal_approvals;
pub mod trae;
pub mod transcript;
pub mod vibe_proxy;
pub mod worktree;
pub mod worktree_setup;
pub mod wsl;
