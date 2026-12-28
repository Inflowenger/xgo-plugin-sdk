// Package xgosdk is a thin event-style facade over the Inflowenger Go plugin
// SDK (sdkv1) for XGo plugins.
//
// It does not reimplement inflowv1 — every call goes to sdkv1. The point is
// XGo's onAction lambdas:
//
//	p.onAction "echo", job => {
//	    job.done {"ok": true}
//	}
package xgosdk

import "github.com/Inflowenger/go-plugin-sdk/sdkv1"

// Plugin wraps sdkv1.Plugin with event-registration helpers for XGo.
type Plugin struct {
	*sdkv1.Plugin
}

// New builds a plugin via sdkv1.NewPlugin.
func New(opts ...func(*sdkv1.Plugin) error) (*Plugin, error) {
	p, err := sdkv1.NewPlugin(opts...)
	if err != nil {
		return nil, err
	}
	return &Plugin{Plugin: p}, nil
}

// OnAction registers an action handler — the XGo form is:
//
//	onAction "echo", job => { ... }
func (p *Plugin) OnAction(method string, fn func(sdkv1.Job)) {
	p.AddAction(sdkv1.Action{
		Method:         method,
		Title:          method,
		RequestHandler: fn,
	})
}

// OnActionWithMeta registers an action with title + description.
//
//	onActionWithMeta "echo", "Echo", "Echo the body", job => { ... }
func (p *Plugin) OnActionWithMeta(method, title, description string, fn func(sdkv1.Job)) {
	p.AddAction(sdkv1.Action{
		Method:         method,
		Title:          title,
		Description:    description,
		RequestHandler: fn,
	})
}

// OnActionWithForm registers an action that serves a canvas form
// (inflow.v1.<PLUGIN_ID>.<method>.@form), same as sdkv1.Action.Form.
//
//	form := formkit.New("HTTP Call").Add(...).Build()
//	p.onActionWithForm "http.call", "HTTP Call", "Outbound request", form, job => { ... }
func (p *Plugin) OnActionWithForm(method, title, description string, form sdkv1.FormBuilder, fn func(sdkv1.Job)) {
	p.AddAction(sdkv1.Action{
		Method:         method,
		Title:          title,
		Description:    description,
		Form:           form,
		RequestHandler: fn,
	})
}

// OnActionWithFormIcon is OnActionWithForm plus an mdi icon for the palette.
//
//	p.onActionWithFormIcon "http.call", "HTTP Call", "Outbound request", "mdi-web", form, job => { ... }
func (p *Plugin) OnActionWithFormIcon(method, title, description, icon string, form sdkv1.FormBuilder, fn func(sdkv1.Job)) {
	p.AddAction(sdkv1.Action{
		Method:         method,
		Title:          title,
		Description:    description,
		Icon:           sdkv1.Icon{Icon: icon},
		Form:           form,
		RequestHandler: fn,
	})
}

// OnSettings registers the onboarding / settings form + submit handler
// (sdkv1.RequiredParams).
//
//	p.onSettings form, req => {
//	    sdkv1.Response{Data: {"ok": true}}
//	}
func (p *Plugin) OnSettings(form sdkv1.FormBuilder, submit func(sdkv1.Request) sdkv1.Response) {
	p.RequiredParams(&sdkv1.Settings{
		FormBuilder:   form,
		SubmitHandler: submit,
	})
}
