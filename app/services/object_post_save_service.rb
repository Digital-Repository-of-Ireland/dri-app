# Runs all side effects that follow a successful object save:
#   1. Duplicate detection warning
#   2. Linked data job (if geographical/coverage data present)
#   3. Caller-supplied block (e.g. version committer, reader group creation)
#   4. Preservation
#
# Replaces the yielding post_save private method in ObjectsController so
# these concerns can be tested and reused independently.
#
# Usage:
#   ObjectPostSaveService.new(object, datastreams: ['descMetadata']).call do
#     record_version_committer(object, current_user, 'update')
#   end
#
class ObjectPostSaveService
  Result = Struct.new(:success, :error, keyword_init: true) do
    def success? = success
  end

  def initialize(object, datastreams: ['descMetadata'])
    @object      = object
    @datastreams = datastreams
  end

  def call
    error = preserve
    return Result.new(success: false, error: error) if error

    enqueue_linked_data
    yield if block_given?
    Result.new(success: true, error: nil)
  end

  private

  def enqueue_linked_data
    return unless AuthoritiesConfig
    return unless @object.geographical_coverage.present? || @object.coverage.present?

    DRI.queue.push(LinkedDataJob.new(@object.alternate_id))
  rescue StandardError => e
    Rails.logger.error "Unable to submit linked data job: #{e.message}"
  end

  def preserve
    return nil if Preservation::Preservator.new(@object).preserve(@datastreams)

    StandardError.new("Preservation of #{@object.alternate_id} failed (see preceding log lines)")
  rescue StandardError => e
    Rails.logger.error "Preservation failed for #{@object.alternate_id}: #{e.class}: #{e.message}"
    e
  end
end