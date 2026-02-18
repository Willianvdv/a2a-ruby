# frozen_string_literal: true

##
# FastA2A Compatibility Test Suite
#
# This test suite validates compatibility with FastA2A (PydanticAI's A2A server implementation)
# for A2A Protocol v0.3.0.
#
# Tests cover the 5 bugs identified during integration testing:
# 1. Rails::Engine constant resolution
# 2. Agent card endpoint path (/.well-known/agent-card.json)
# 3. send_message JSON-RPC params structure
# 4. AgentCard optional fields with defaults
# 5. TaskStatus timestamp field
#
RSpec.describe "FastA2A Compatibility", :compliance do
  describe "Bug 2: Agent Card Endpoint Path" do
    it "uses .well-known/agent-card.json per A2A spec §5.3" do
      # Verify the endpoint path is correct in the HTTP client
      client_code = File.read("lib/a2a/client/http_client.rb")
      expect(client_code).to include('/.well-known/agent-card.json')
      expect(client_code).not_to include('@connection.get("/agent-card")')
    end
  end

  describe "Bug 3: send_message JSON-RPC Params Structure" do
    it "wraps message in { message: ... } per A2A spec §7.1.1" do
      # Verify both sync and streaming methods wrap params correctly
      client_code = File.read("lib/a2a/client/http_client.rb")
      expect(client_code).to include('build_json_rpc_request("message/send", { message: message.to_h })')
      expect(client_code).to include('build_json_rpc_request("message/stream", { message: message.to_h })')
    end
  end

  describe "Bug 4: AgentCard Optional Fields" do
    context "with minimal required fields only" do
      it "uses defaults for preferredTransport, defaultInputModes, defaultOutputModes" do
        card = A2A::Types::AgentCard.new(
          name: "Test Agent",
          description: "Test description",
          version: "1.0.0",
          url: "https://example.com",
          skills: [],
          capabilities: A2A::Types::AgentCapabilities.new
        )

        expect(card.preferred_transport).to eq("JSONRPC")
        expect(card.default_input_modes).to eq(["text"])
        expect(card.default_output_modes).to eq(["text"])
      end
    end

    context "parsing FastA2A response (camelCase)" do
      it "parses agent card with all fields present" do
        fast_a2a_card = {
          "name" => "FastA2A Agent",
          "description" => "Test agent from FastA2A",
          "version" => "1.0.0",
          "url" => "https://example.com",
          "preferredTransport" => "JSONRPC",
          "skills" => [],
          "capabilities" => {},
          "defaultInputModes" => ["text"],
          "defaultOutputModes" => ["text"]
        }

        card = A2A::Types::AgentCard.from_h(fast_a2a_card)
        expect(card.preferred_transport).to eq("JSONRPC")
        expect(card.default_input_modes).to eq(["text"])
        expect(card.default_output_modes).to eq(["text"])
      end

      it "parses agent card without optional fields (using defaults)" do
        minimal_fast_a2a_card = {
          "name" => "FastA2A Agent",
          "description" => "Minimal agent from FastA2A",
          "version" => "1.0.0",
          "url" => "https://example.com",
          "skills" => [],
          "capabilities" => {}
          # Note: preferredTransport, defaultInputModes, defaultOutputModes omitted
        }

        card = A2A::Types::AgentCard.from_h(minimal_fast_a2a_card)
        expect(card.preferred_transport).to eq("JSONRPC")
        expect(card.default_input_modes).to eq(["text"])
        expect(card.default_output_modes).to eq(["text"])
      end

      it "accepts empty arrays for skills and capabilities" do
        card_with_empty_arrays = {
          "name" => "Test Agent",
          "description" => "Test",
          "version" => "1.0.0",
          "url" => "https://example.com",
          "skills" => [],
          "capabilities" => {}
        }

        expect do
          A2A::Types::AgentCard.from_h(card_with_empty_arrays)
        end.not_to raise_error
      end
    end
  end

  describe "Bug 5: TaskStatus Timestamp Field" do
    context "parsing FastA2A task status response" do
      it "accepts timestamp field per A2A spec §6.2" do
        fast_a2a_status = {
          "state" => "working",
          "message" => "Processing request",
          "timestamp" => "2026-02-18T11:30:41.470908"
        }

        status = A2A::Types::TaskStatus.from_h(fast_a2a_status)
        expect(status.state).to eq("working")
        expect(status.timestamp).to eq("2026-02-18T11:30:41.470908")
      end

      it "works without timestamp field (optional)" do
        status_without_timestamp = {
          "state" => "completed",
          "message" => "Done"
        }

        status = A2A::Types::TaskStatus.from_h(status_without_timestamp)
        expect(status.state).to eq("completed")
        expect(status.timestamp).to be_nil
      end
    end

    context "TaskStatus serialization" do
      it "includes timestamp in to_h output when present" do
        status = A2A::Types::TaskStatus.new(
          state: "working",
          timestamp: "2026-02-18T11:30:41.470908"
        )

        # to_h returns camelCase keys by default
        hash = status.to_h
        expect(hash["timestamp"]).to eq("2026-02-18T11:30:41.470908")
      end

      it "omits timestamp from to_h output when nil (default behavior)" do
        status = A2A::Types::TaskStatus.new(state: "working")
        hash = status.to_h
        # BaseModel.to_h excludes nil values by default
        expect(hash).not_to have_key("timestamp")
      end
    end
  end

  describe "Full FastA2A Integration Scenario" do
    it "handles complete agent card response from FastA2A" do
      # Simulate a real FastA2A agent card response
      fast_a2a_response = {
        "name" => "FastA2A Test Agent",
        "description" => "PydanticAI-based A2A agent",
        "version" => "0.3.0",
        "url" => "https://fasta2a.example.com",
        "preferredTransport" => "JSONRPC",
        "skills" => [
          {
            "id" => "test_skill",
            "name" => "Test Skill",
            "description" => "A test skill from FastA2A"
          }
        ],
        "capabilities" => {
          "streaming" => true,
          "pushNotifications" => false
        },
        "defaultInputModes" => ["text/plain"],
        "defaultOutputModes" => ["application/json"]
      }

      card = A2A::Types::AgentCard.from_h(fast_a2a_response)
      expect(card.name).to eq("FastA2A Test Agent")
      expect(card.preferred_transport).to eq("JSONRPC")
      expect(card.skills.length).to eq(1)
      expect(card.skills.first.id).to eq("test_skill")
      expect(card.capabilities.streaming?).to be true
      expect(card.default_input_modes).to eq(["text/plain"])
      expect(card.default_output_modes).to eq(["application/json"])
    end

    it "handles task status with timestamp from FastA2A" do
      # Simulate a FastA2A task status update
      fast_a2a_task = {
        "id" => "task-123",
        "contextId" => "context-456",
        "kind" => "task",
        "status" => {
          "state" => "working",
          "message" => "Processing with FastA2A",
          "progress" => 0.5,
          "timestamp" => "2026-02-18T11:30:41.470908"
        }
      }

      task = A2A::Types::Task.from_h(fast_a2a_task)
      expect(task.status.state).to eq("working")
      expect(task.status.timestamp).to eq("2026-02-18T11:30:41.470908")
      expect(task.status.progress).to eq(0.5)
    end
  end

  describe "camelCase/snake_case Conversion" do
    it "converts FastA2A camelCase to Ruby snake_case automatically" do
      camel_case_data = {
        "preferredTransport" => "JSONRPC",
        "defaultInputModes" => ["text"],
        "defaultOutputModes" => ["text"],
        "supportsAuthenticatedExtendedCard" => true
      }

      # Test that BaseModel.from_h correctly converts keys
      card_data = camel_case_data.merge({
        "name" => "Test",
        "description" => "Test",
        "version" => "1.0.0",
        "url" => "https://example.com",
        "skills" => [],
        "capabilities" => {}
      })

      card = A2A::Types::AgentCard.from_h(card_data)
      expect(card.preferred_transport).to eq("JSONRPC")
      expect(card.default_input_modes).to eq(["text"])
      expect(card.default_output_modes).to eq(["text"])
      expect(card.supports_authenticated_extended_card).to be true
    end

    it "converts Ruby snake_case to camelCase for FastA2A responses" do
      card = A2A::Types::AgentCard.new(
        name: "Test",
        description: "Test",
        version: "1.0.0",
        url: "https://example.com",
        skills: [],
        capabilities: A2A::Types::AgentCapabilities.new
      )

      hash = card.to_h(camel_case: true)
      expect(hash).to have_key("preferredTransport")
      expect(hash).to have_key("defaultInputModes")
      expect(hash).to have_key("defaultOutputModes")
      expect(hash).not_to have_key(:preferred_transport)
      expect(hash).not_to have_key(:default_input_modes)
      expect(hash).not_to have_key(:default_output_modes)
    end
  end
end
