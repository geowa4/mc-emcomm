defmodule McEmcommWeb.OperationLive.RadioPlan do
  @moduledoc "An operation's ICS 205 for members, to read and print (§35)."

  use McEmcommWeb, :live_view

  import McEmcommWeb.FrequencyComponents

  alias McEmcomm.Accounts.Scope
  alias McEmcomm.Operations

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    operation = Operations.get_operation!(id)

    {:ok,
     assign(socket,
       page_title: "ICS 205: #{operation.title}",
       operation: operation,
       plan: operation.radio_plan,
       admin?: Scope.admin?(socket.assigns.current_scope)
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} active_net={@active_net}>
      <.header>
        Radio plan
        <:subtitle>{@operation.title}</:subtitle>
        <:actions>
          <.link
            :if={@admin?}
            id="edit-radio-plan"
            navigate={~p"/admin/operations/#{@operation.id}/ics-205"}
            class="btn btn-outline"
          >
            Edit radio plan
          </.link>
          <.print_button :if={@plan} id="print-205" />
        </:actions>
      </.header>

      <.ics_205 :if={@plan} id="ics-205" title={@operation.title} plan={@plan} />
      <p :if={!@plan} id="radio-plan-empty" class="text-base-content/60">
        This operation has no radio plan yet.
      </p>

      <.link
        id="radio-plan-back"
        navigate={~p"/app/operations/#{@operation.id}"}
        class="link mt-4 inline-block"
      >
        &larr; Back to the operation
      </.link>
    </Layouts.app>
    """
  end
end
