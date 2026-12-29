defmodule McEmcomm.RadioPlanTest do
  use McEmcomm.DataCase, async: true

  import McEmcomm.McEmcommFixtures

  alias McEmcomm.Frequencies
  alias McEmcomm.Operations

  setup do
    %{operation: operation_fixture()}
  end

  defp channels(operation), do: Operations.get_radio_plan(operation.id).channels
  defp names(operation), do: operation |> channels() |> Enum.map(& &1.channel_name)

  test "an operation has one plan, and saving again changes it", %{operation: operation} do
    assert Operations.get_radio_plan(operation.id) == nil

    assert {:ok, plan} = Operations.save_radio_plan(operation, %{"prepared_by" => "A"})
    assert plan.period_from == operation.starts_at
    assert plan.period_to == operation.ends_at

    assert {:ok, again} = Operations.save_radio_plan(operation, %{"prepared_by" => "B"})
    assert again.id == plan.id
    assert Operations.get_operation!(operation.id).radio_plan.prepared_by == "B"
  end

  test "a refused save creates nothing", %{operation: operation} do
    assert {:error, changeset} =
             Operations.save_radio_plan(operation, %{"period_to" => operation.starts_at})

    assert %{period_to: ["must be after the start of the period"]} = errors_on(changeset)
    assert Operations.get_radio_plan(operation.id) == nil
  end

  test "adding copies the details in list order and skips what is there", %{operation: operation} do
    uhf = frequency_fixture(%{band: :"70cm", channel_name: "UHF", rx_frequency: "444.1"})
    vhf = frequency_fixture(%{channel_name: "VHF"})
    hf = frequency_fixture(%{band: :"40m", channel_name: "HF", rx_frequency: "7.2"})

    assert {:ok, 2} =
             Operations.add_radio_plan_channels(operation, [uhf.id, vhf.id, -1], %{
               "prepared_by" => "Preparer"
             })

    assert {:ok, 1} = Operations.add_radio_plan_channels(operation, [hf.id, vhf.id])
    assert names(operation) == ~w(VHF UHF HF)
    assert Operations.get_radio_plan(operation.id).prepared_by == "Preparer"

    [copy | _] = channels(operation)

    for field <- Frequencies.Frequency.channel_fields() do
      assert Map.fetch!(copy, field) == Map.fetch!(Repo.reload!(vhf), field)
    end
  end

  test "adding nothing creates no plan", %{operation: operation} do
    assert {:ok, 0} = Operations.add_radio_plan_channels(operation, [-1])
    assert Operations.get_radio_plan(operation.id) == nil
  end

  test "a plan keeps its copy when the frequency changes or goes", %{operation: operation} do
    frequency = frequency_fixture(%{channel_name: "Before"})
    {:ok, 1} = Operations.add_radio_plan_channels(operation, [frequency.id])

    {:ok, _} =
      Frequencies.update_frequency(frequency, %{channel_name: "After", rx_frequency: "147"})

    assert names(operation) == ["Before"]

    {:ok, _} = Frequencies.delete_frequency(frequency)
    assert [%{channel_name: "Before", frequency_id: nil, rx_frequency: rx}] = channels(operation)
    assert Decimal.equal?(rx, "146.94")
  end

  test "editing a channel changes only the plan's own fields", %{operation: operation} do
    frequency = frequency_fixture(%{remarks: "Original"})
    {:ok, 1} = Operations.add_radio_plan_channels(operation, [frequency.id])
    [channel] = channels(operation)

    {:ok, saved} =
      Operations.update_radio_plan_channel(channel, %{
        "function" => "Command",
        "remarks" => "Reworded",
        "channel_name" => "Forged",
        "rx_frequency" => "1"
      })

    assert {saved.function, saved.remarks} == {"Command", "Reworded"}
    assert saved.channel_name == frequency.channel_name
    assert Decimal.equal?(saved.rx_frequency, "146.94")
    assert Frequencies.get_frequency(frequency.id).remarks == "Original"

    {:ok, _} = Operations.remove_radio_plan_channel(channel)
    {:ok, _} = Operations.remove_radio_plan_channel(channel)
    assert {:error, _} = Operations.update_radio_plan_channel(channel, %{"function" => "Late"})
  end

  test "channels move one place and stop at the ends", %{operation: operation} do
    ids =
      for {name, rx} <- [{"A", "146.1"}, {"B", "146.2"}, {"C", "146.3"}],
          do: frequency_fixture(%{channel_name: name, rx_frequency: rx}).id

    {:ok, 3} = Operations.add_radio_plan_channels(operation, ids)
    plan = Operations.get_radio_plan(operation.id)
    [a, _b, c] = plan.channels

    :ok = Operations.move_radio_plan_channel(plan, c.id, :up)
    assert names(operation) == ~w(A C B)
    :ok = Operations.move_radio_plan_channel(plan, a.id, :up)
    assert names(operation) == ~w(A C B)
    :ok = Operations.move_radio_plan_channel(plan, a.id, :down)
    assert names(operation) == ~w(C A B)
    :ok = Operations.move_radio_plan_channel(plan, -1, :down)
    assert names(operation) == ~w(C A B)
  end

  test "deleting the operation deletes its plan", %{operation: operation} do
    {:ok, 1} = Operations.add_radio_plan_channels(operation, [frequency_fixture().id])
    {:ok, _} = Operations.delete_operation(operation)
    assert Operations.get_radio_plan(operation.id) == nil
  end
end
